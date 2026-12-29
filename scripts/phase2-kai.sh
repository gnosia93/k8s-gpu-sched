#!/usr/bin/env bash
# Phase 2: KAI Scheduler v0.22.0 (fake-gpu 노드 8대 x GPU 8 = 64 GPU)
#
# Kueue Phase 1과 같은 조건:
#   계층 Queue gpu-pool 아래 team-a quota 32 / team-b 16 / team-c 16, limit 64
#   Job은 batch/v1 Indexed Job + kai.scheduler/batch-min-member annotation(= Pod 수)으로 gang을 건다.
#   PriorityClass: KAI 기본 train(50, preemptible) = low/normal, build-preemptible(75) = high
#   (100 이상은 non-preemptible이라 quota를 넘어 빌려 쓸 수 없음)
#
# 사용법: scripts/phase2-kai.sh <install|k0|k2|k3|k4|k5|all|clean|uninstall>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=results/phase2-kai
OUT=${OUT}${OUT_SUFFIX:+-$OUT_SUFFIX}
mkdir -p "$OUT"
NSS="kai-a kai-b kai-c"

install() {
  helm upgrade --install kai-scheduler oci://ghcr.io/kai-scheduler/kai-scheduler/kai-scheduler --version v0.22.0 \
    -n kai-scheduler --create-namespace -f manifests/kai/values.yaml --wait --timeout 5m
  kubectl apply -f manifests/kai/queues.yaml
  for ns in $NSS; do kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -; done
  kubectl -n kai-scheduler get pods -o wide
  kubectl get queues.scheduling.run.ai
}

uninstall() {
  clean
  kubectl delete -f manifests/kai/queues.yaml --ignore-not-found
  helm uninstall kai-scheduler -n kai-scheduler || true
}

clean() {
  for ns in $NSS baseline; do
    kubectl -n "$ns" delete job,svc -l app.kubernetes.io/part-of=gpu-sched-test --ignore-not-found --wait=true >/dev/null 2>&1 || true
    kubectl -n "$ns" wait --for=delete pod -l job-name --timeout=120s >/dev/null 2>&1 || true
  done
}

# submit <ns> <queue> <name> <replicas> <gpu> <priorityclass> [duration] [extra env...]
submit() {
  local ns=$1 queue=$2 name=$3 replicas=$4 gpu=$5 prio=$6 dur=${7:-900}
  shift 7 || shift $#
  env BACKOFF_LIMIT="${BACKOFF_LIMIT:-0}" NAME="$name" NS="$ns" REPLICAS="$replicas" GPU="$gpu" DURATION="$dur" SCHEDULER=kai-scheduler PRIORITY_CLASS="$prio" \
    POD_LABELS="kai.scheduler/queue: ${queue}" JOB_LABELS="kai.scheduler/queue: ${queue}" \
    JOB_ANNOTATIONS="kai.scheduler/batch-min-member: \"${replicas}\"" "$@" ./scripts/gen-dist-job.sh | kubectl create -f - >/dev/null
  echo "$(date -u +%T) submitted $ns/$name queue=$queue replicas=$replicas gpu/pod=$gpu prio=$prio"
}

queue_usage() {
  kubectl get queues.scheduling.run.ai -o json | jq -r '
    ["QUEUE","GPU_ALLOCATED","GPU_QUOTA","GPU_LIMIT"],
    (.items[] | [ .metadata.name, (.status.allocated["nvidia.com/gpu"] // .status.allocated.gpu // "0"),
        (.spec.resources.gpu.quota // "-"), (.spec.resources.gpu.limit // "-") ]) | @tsv' | column -t
}

pg_status() {
  kubectl get podgroups.scheduling.run.ai -A -o json | jq -r '
    ["NAMESPACE","PODGROUP","QUEUE","PRIORITY","MIN","LAST_CONDITION"],
    (.items | map(select(.metadata.namespace|startswith("kai-"))) | sort_by(.metadata.namespace, .metadata.creationTimestamp)[] |
      [ .metadata.namespace, .metadata.name, .spec.queue, (.spec.priorityClassName // "-"), (.spec.minMember // "-"),
        ((.status.schedulingConditions // []) | last | if . then "\(.type):\(.reason // ""):\((.message // "")[0:70])" else "-" end) ]) | @tsv' | column -t -s $'	'
}

pods_status() {
  kubectl get pods -A -l job-name -o json | jq -r '
    [.items[] | select(.metadata.namespace|startswith("kai-")) | {j: .metadata.labels["job-name"], p: .status.phase}] |
    group_by(.j)[] | "\(.[0].j): " + ([group_by(.p)[] | "\(.[0].p)=\(length)"] | join(" "))'
}

job_status() {
  kubectl get jobs -A -l app.kubernetes.io/part-of=gpu-sched-test -o json | jq -r '
    ["JOB","ACTIVE","FAILED_PODS","STATE"],
    (.items | map(select(.metadata.namespace|startswith("kai-"))) | sort_by(.metadata.namespace, .metadata.name)[] |
      [ "\(.metadata.namespace)/\(.metadata.name)", (.status.active // 0), (.status.failed // 0),
        ((.status.conditions // []) | map(select(.status=="True") | .type) | join(",") | if .=="" then "Running/Waiting" else . end) ]) | @tsv' | column -t
}

snapshot() {
  echo "### $(date -u +%FT%TZ) $1"
  echo
  echo '```'
  queue_usage; echo; pg_status; echo; pods_status; echo; job_status
  echo '```'
  echo
}

# ---------------------------------------------------------------------------
k0() {  # Phase 0와 같은 deadlock 조건 (Pod 10 x GPU 4 Job 2개)
  clean
  {
    echo "## K0. Phase 0 deadlock 조건 (Job 2개, Pod 10 x GPU 4 = 40 GPU)을 KAI gang으로"
    echo
    for t in 1 2 3; do
      clean
      submit kai-a team-a job-a 10 4 train 600 & submit kai-a team-a job-b 10 4 train 600 & wait
      sleep 45
      snapshot "trial $t, 45s 후: 한 Job만 Pod 10개 Running, 다른 Job은 Pod 0개 Running이어야 함"
    done
  } | tee "$OUT/k0-gang-deadlock.md"
  clean
}

k2() {  # 같은 Queue 안 우선순위 선점
  clean
  {
    echo "## K2. 같은 Queue 안 우선순위 선점 (build-preemptible 75 > train 50)"
    echo
    echo "B, C가 deserved를 채우고, A가 train 2개로 32를 채운 뒤 build-preemptible 1개(16 GPU)를 제출한다."
    echo
    submit kai-b team-b b-1 2 8 train; submit kai-c team-c c-1 2 8 train
    submit kai-a team-a a-low-1 2 8 train; submit kai-a team-a a-low-2 2 8 train
    sleep 45
    snapshot "high 제출 전"
    submit kai-a team-a a-high-1 2 8 build-preemptible
    sleep 60
    snapshot "high 제출 60s 후"
    sleep 120
    snapshot "high 제출 180s 후"
    echo "Evict 이벤트:"
    echo '```'
    kubectl get events -n kai-a --field-selector reason=Evict -o custom-columns=OBJ:.involvedObject.name,MSG:.message 2>/dev/null | tail -4
    kubectl get events -n kai-a -o custom-columns=REASON:.reason,OBJ:.involvedObject.name,MSG:.message | grep -iE "preempt|evict" | tail -4 || true
    echo '```'
  } | tee "$OUT/k2-priority-preemption.md"
  clean
}

k3() {  # Queue 간 빌려 쓰기와 회수
  clean
  {
    echo "## K3. Queue 간 빌려 쓰기와 회수 (quota / over-quota, reclaim)"
    echo
    echo "B, C가 비어 있을 때 A가 16 GPU Job 4개(64 GPU)를 제출한다. 이어서 B가 16 GPU Job 1개를 제출한다."
    echo
    for i in 1 2 3 4; do submit kai-a team-a a-$i 2 8 train; sleep 2; done
    sleep 45
    snapshot "A가 빌려 쓰는 상태"
    submit kai-b team-b b-1 2 8 train
    sleep 60
    snapshot "B 제출 60s 후 (A가 빌린 GPU 회수)"
    sleep 120
    snapshot "B 제출 180s 후"
  } | tee "$OUT/k3-borrow-reclaim.md"
  clean
}

k4() {  # 공정 분배: C가 비운 16 GPU를 A, B가 경쟁
  clean
  {
    echo "## K4. 공정 분배"
    echo
    echo "C는 비어 있고, A가 GPU 8짜리 짧은 Job(Pod 1개, 90초) 12개를 먼저 제출하고 30초 뒤 B가 12개를 제출한다."
    echo
    for i in $(seq 1 12); do submit kai-a team-a a-$i 1 8 train 90 & done; wait
    sleep 30
    for i in $(seq 1 12); do submit kai-b team-b b-$i 1 8 train 90 & done; wait
    prev=0
    for t in 30 120 240; do
      sleep $(( t - prev )); prev=$t
      snapshot "B 제출 ${t}s 후"
    done
  } | tee "$OUT/k4-fair-sharing.md"
  clean
}

k5() {  # 실제 노드 부족: Pod 단위 gang
  clean
  {
    echo "## K5. 실제 노드가 부족한 경우 (노드 1대 cordon, 실제 GPU 56)"
    echo
    echo "A가 Pod 8 x GPU 8 = 64 GPU Job을 제출한다. KAI gang은 8개를 모두 배치할 수 없으면 하나도 bind하지 않아야 한다."
    echo
    victim=$(kubectl get nodes -l role=fake-gpu -o name | head -1)
    kubectl cordon "$victim" >/dev/null && echo "cordon: $victim"
    echo
    submit kai-a team-a big-1 8 8 train 600
    sleep 60
    snapshot "60s 후"
    echo '```'
    kubectl -n kai-a get events --field-selector involvedObject.kind=Pod -o custom-columns=REASON:.reason,MSG:.message | tail -3
    echo '```'
    kubectl uncordon "$victim" >/dev/null && echo "uncordon: $victim"
    sleep 30
    snapshot "uncordon 30s 후: 8개 모두 Running이어야 함"
  } | tee "$OUT/k5-gang-node-shortage.md"
  clean
}

n1() {  # 실행 중 노드 장애 (Kueue S8과 같은 절차)
  clean
  {
    echo "## N1. 실행 중 노드 장애 (drain) - KAI Scheduler"
    echo
    echo "Pod 8 x GPU 8 Job(backoffLimit 6, gang minMember 8)이 Running일 때 노드 1대를 drain한다. 대체 Pod는 놓을 자리가 없다."
    echo "Kueue(S8)는 Workload 전체를 evict하고 노드가 복구될 때까지 재admission을 보류했다. 여기서는 남은 Pod 7개가 GPU를 붙잡고 있는지 본다."
    echo
    BACKOFF_LIMIT=6 submit kai-a team-a big-1 8 8 train 900
    sleep 40
    snapshot "drain 전"
    victim=$(kubectl -n kai-a get pods -l job-name=big-1 -o jsonpath='{.items[0].spec.nodeName}')
    [[ -z "$victim" ]] && { echo "Running Pod 없음, 중단"; return; }
    echo "drain: $victim ($(date -u +%T))"
    kubectl drain "$victim" --ignore-daemonsets --delete-emptydir-data --force --grace-period=1 --pod-selector=job-name=big-1 >/dev/null 2>&1 || true
    sleep 30
    snapshot "drain 30s 후"
    sleep 60
    snapshot "drain 90s 후: 남은 Pod가 GPU를 계속 붙잡고 있는가"
    echo '```'
    kubectl -n kai-a get events --sort-by=.lastTimestamp -o custom-columns=REASON:.reason,OBJ:.involvedObject.name,MSG:.message | grep -v -E "Pulled|Created|Started|Scheduled" | tail -8 | cut -c1-220
    echo '```'
    kubectl uncordon "$victim" >/dev/null && echo "uncordon: $victim ($(date -u +%T))"
    sleep 60
    snapshot "uncordon 60s 후"
  } | tee "$OUT/n1-node-failure.md"
  clean
}

k9() {  # 실행 중 우선순위 올리기: operator가 바꿀 수 있는 필드가 선점에 반영되는가
  clean
  {
    echo "## K9. 실행 중 우선순위 올리기 (KAI Scheduler)"
    echo
    echo "B, C가 자기 몫을 채우고 A가 train(50) 2개로 32를 채운다. A가 train 1개(a-3)를 더 제출하면 자리가 없어 Pending이다."
    echo "1단계: a-3의 PodGroup \`spec.priorityClassName\`을 build-preemptible(75)로 바꾼다. 2단계: Job에 \`priorityClassName\` label을 붙인다."
    echo
    submit kai-b team-b b-1 2 8 train; submit kai-c team-c c-1 2 8 train
    submit kai-a team-a a-1 2 8 train; submit kai-a team-a a-2 2 8 train
    sleep 40
    submit kai-a team-a a-3 2 8 train
    sleep 30
    snapshot "변경 전: a-3 Pending"
    pg=$(kubectl -n kai-a get podgroups.scheduling.run.ai -o name | grep "pg-a-3-" | head -1)
    echo "1단계: kubectl patch $pg spec.priorityClassName=build-preemptible ($(date -u +%T))"
    kubectl -n kai-a patch "$pg" --type=merge -p '{"spec":{"priorityClassName":"build-preemptible"}}' 2>&1 | sed 's/^/    /'
    sleep 15
    echo "15초 뒤 PodGroup priorityClassName: $(kubectl -n kai-a get "$pg" -o jsonpath='{.spec.priorityClassName}')"
    sleep 60
    snapshot "1단계 75초 후"
    echo "2단계: kubectl label job a-3 priorityClassName=build-preemptible ($(date -u +%T))"
    kubectl -n kai-a label job a-3 priorityClassName=build-preemptible --overwrite 2>&1 | sed 's/^/    /'
    sleep 15
    echo "15초 뒤 PodGroup priorityClassName: $(kubectl -n kai-a get podgroups.scheduling.run.ai -o json | jq -r '.items[] | select(.metadata.name|startswith("pg-a-3-")) | .spec.priorityClassName')"
    sleep 60
    snapshot "2단계 75초 후"
    echo '```'
    kubectl get events -n kai-a --sort-by=.lastTimestamp -o custom-columns=REASON:.reason,OBJ:.involvedObject.name,MSG:.message | grep -iE "evict|preempt" | tail -4 | cut -c1-200
    echo '```'
  } | tee "$OUT/k9-priority-raise.md"
  clean
}

k11() {  # 마감 시각 기반 우선순위 올리기 controller (BACKEND=kai: Pending Job만 높은 PriorityClass로 다시 만든다)
  clean
  {
    echo "## K11. 마감 시각 기반 우선순위 올리기 controller (KAI Scheduler)"
    echo
    echo "PodGroup 변경은 pod-grouper가 되돌리므로(K9), controller는 **아직 Pod가 bind되지 않은 Job만** delete → create로 다시 만든다."
    echo "B, C가 자기 몫을 채우고 A가 train(50) 2개로 32를 채운다. A가 train Job 2개를 더 제출한다(자리가 없어 Pending)."
    echo "- a-urgent: deadline = 지금 + 5분 → build(100)로 다시 만들어져 a-1 또는 a-2를 선점해야 함"
    echo "- a-later: deadline = 지금 + 5일 → 그대로"
    echo "- a-1(이미 실행 중): deadline = 지금 + 5분 → 실행 중이라 다시 만들지 않아야 함"
    echo
    submit kai-b team-b b-1 2 8 train; submit kai-c team-c c-1 2 8 train
    submit kai-a team-a a-1 2 8 train; submit kai-a team-a a-2 2 8 train
    sleep 40
    submit kai-a team-a a-urgent 2 8 train; submit kai-a team-a a-later 2 8 train
    kubectl -n kai-a annotate job a-urgent example.com/deadline="$(date -u -d '+5 min' +%FT%TZ)" >/dev/null
    kubectl -n kai-a annotate job a-later example.com/deadline="$(date -u -d '+5 day' +%FT%TZ)" >/dev/null
    kubectl -n kai-a annotate job a-1 example.com/deadline="$(date -u -d '+5 min' +%FT%TZ)" >/dev/null
    sleep 30
    snapshot "controller 실행 전"
    echo '```'
    BACKEND=kai HIGH_WITHIN=600 NORMAL_WITHIN=3600 ONCE=1 ./scripts/deadline-priority-controller.sh
    echo '```'
    sleep 75
    snapshot "controller 실행 75초 후: a-urgent가 build로 Running, a-later는 Pending, a-1은 그대로여야 함"
    echo '```'
    kubectl -n kai-a get jobs -o custom-columns=JOB:.metadata.name,PRIORITY:.spec.template.spec.priorityClassName,RECREATED:.metadata.annotations.example\.com/recreated-by
    echo
    kubectl get events -n kai-a --sort-by=.lastTimestamp -o custom-columns=REASON:.reason,OBJ:.involvedObject.name,MSG:.message | grep -iE "evict|preempt" | tail -6 | cut -c1-200
    echo '```'
  } | tee "$OUT/k11-deadline-controller.md"
  clean
}

case "${1:-}" in
  install|uninstall|clean|k0|k2|k3|k4|k5|n1|k9|k11) "$1" ;;
  all) for s in k0 k2 k3 k4 k5; do "$s"; done ;;
  *) echo "usage: $0 <install|k0|k2|k3|k4|k5|all|clean|uninstall>"; exit 1 ;;
esac
