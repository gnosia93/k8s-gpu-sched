#!/usr/bin/env bash
# Phase 2: Volcano v1.16.1 (fake-gpu 노드 8대 x GPU 8 = 64 GPU)
#
# Kueue Phase 1과 같은 조건:
#   Queue team-a deserved 32 / team-b 16 / team-c 16, capability 64, reclaimable
#   Job은 batch/v1 Indexed Job + PodGroup(minMember = Pod 수)으로 gang을 건다.
#
# 사용법: scripts/phase2-volcano.sh <install|v0|v2|v3|v4|v5|all|clean|uninstall>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=results/phase2-volcano
OUT=${OUT}${OUT_SUFFIX:+-$OUT_SUFFIX}
mkdir -p "$OUT"
NSS="vc-a vc-b vc-c"

install() {
  helm repo add volcano-sh https://volcano-sh.github.io/helm-charts >/dev/null 2>&1 || true
  helm repo update volcano-sh >/dev/null
  helm upgrade --install volcano volcano-sh/volcano --version 1.16.1 \
    -n volcano-system --create-namespace -f manifests/volcano/values.yaml --wait --timeout 5m
  kubectl apply -f manifests/volcano/priorities.yaml
  kubectl apply -f manifests/volcano/queue-team-a.yaml -f manifests/volcano/queue-team-b.yaml -f manifests/volcano/queue-team-c.yaml
  for ns in $NSS; do kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -; done
  kubectl -n volcano-system get pods -o wide
  kubectl get queues.scheduling.volcano.sh
}

uninstall() {
  clean
  kubectl delete queues.scheduling.volcano.sh team-a team-b team-c --ignore-not-found
  helm uninstall volcano -n volcano-system || true
  kubectl delete -f manifests/volcano/priorities.yaml --ignore-not-found
}

clean() {
  for ns in $NSS baseline; do
    kubectl -n "$ns" delete job,svc,podgroups.scheduling.volcano.sh -l app.kubernetes.io/part-of=gpu-sched-test --ignore-not-found --wait=true >/dev/null 2>&1 || true
    kubectl -n "$ns" wait --for=delete pod -l job-name --timeout=120s >/dev/null 2>&1 || true
  done
}

# submit <ns> <queue> <name> <replicas> <gpu> <priorityclass> [duration] [extra env...]
submit() {
  local ns=$1 queue=$2 name=$3 replicas=$4 gpu=$5 prio=$6 dur=${7:-900}
  shift 7 || shift $#
  cat <<EOF | kubectl create -f - >/dev/null
apiVersion: scheduling.volcano.sh/v1beta1
kind: PodGroup
metadata:
  name: ${name}
  namespace: ${ns}
  labels:
    app.kubernetes.io/part-of: gpu-sched-test
spec:
  minMember: ${replicas}
  queue: ${queue}
  priorityClassName: ${prio}
  minResources:
    nvidia.com/gpu: "$(( replicas * gpu ))"
EOF
  env BACKOFF_LIMIT="${BACKOFF_LIMIT:-0}" NAME="$name" NS="$ns" REPLICAS="$replicas" GPU="$gpu" DURATION="$dur" SCHEDULER=volcano PRIORITY_CLASS="$prio" \
    POD_ANNOTATIONS="scheduling.k8s.io/group-name: ${name}" "$@" ./scripts/gen-dist-job.sh | kubectl create -f - >/dev/null
  echo "$(date -u +%T) submitted $ns/$name queue=$queue replicas=$replicas gpu/pod=$gpu prio=$prio"
}

queue_usage() {
  kubectl get queues.scheduling.volcano.sh -o json | jq -r '
    ["QUEUE","GPU_ALLOCATED","DESERVED","RUNNING","PENDING","INQUEUE"],
    (.items[] | select(.metadata.name|startswith("team-")) |
      [ .metadata.name, (.status.allocated["nvidia.com/gpu"] // "0"), (.spec.deserved["nvidia.com/gpu"] // "-"),
        (.status.running // 0), (.status.pending // 0), (.status.inqueue // 0) ]) | @tsv' | column -t
}

pg_status() {
  kubectl get podgroups.scheduling.volcano.sh -A -l app.kubernetes.io/part-of=gpu-sched-test -o json | jq -r '
    ["NAMESPACE","PODGROUP","QUEUE","PRIORITY","PHASE","RUNNING","MIN","LAST_CONDITION"],
    (.items | sort_by(.metadata.namespace, .metadata.creationTimestamp)[] |
      [ .metadata.namespace, .metadata.name, .spec.queue, .spec.priorityClassName, (.status.phase // "-"),
        (.status.running // 0), .spec.minMember,
        ((.status.conditions // []) | last | if . then "\(.type):\(.reason // "")" else "-" end) ]) | @tsv' | column -t -s $'\t'
}

pods_status() {
  kubectl get pods -A -l job-name -o json | jq -r '
    [.items[] | select(.metadata.namespace|startswith("vc-")) | {j: .metadata.labels["job-name"], p: .status.phase}] |
    group_by(.j)[] | "\(.[0].j): " + ([group_by(.p)[] | "\(.[0].p)=\(length)"] | join(" "))'
}

job_status() {
  kubectl get jobs -A -l app.kubernetes.io/part-of=gpu-sched-test -o json | jq -r '
    ["JOB","ACTIVE","FAILED_PODS","STATE"],
    (.items | map(select(.metadata.namespace|startswith("vc-"))) | sort_by(.metadata.namespace, .metadata.name)[] |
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
v0() {  # Phase 0와 같은 deadlock 조건 (Pod 10 x GPU 4 Job 2개)
  clean
  {
    echo "## V0. Phase 0 deadlock 조건 (Job 2개, Pod 10 x GPU 4 = 40 GPU)을 Volcano gang으로"
    echo
    for t in 1 2 3; do
      clean
      submit vc-a team-a job-a 10 4 vc-normal 600 & submit vc-a team-a job-b 10 4 vc-normal 600 & wait
      sleep 45
      snapshot "trial $t, 45s 후: 한 Job만 Pod 10개 Running, 다른 Job은 Pod 0개 Running이어야 함"
    done
  } | tee "$OUT/v0-gang-deadlock.md"
  clean
}

v2() {  # 같은 Queue 안 우선순위 선점
  clean
  {
    echo "## V2. 같은 Queue 안 우선순위 선점 (preempt action)"
    echo
    echo "B, C가 deserved를 채우고, A가 vc-low 2개로 32를 채운 뒤 vc-high 1개(16 GPU)를 제출한다."
    echo
    submit vc-b team-b b-1 2 8 vc-normal; submit vc-c team-c c-1 2 8 vc-normal
    submit vc-a team-a a-low-1 2 8 vc-low; submit vc-a team-a a-low-2 2 8 vc-low
    sleep 45
    snapshot "high 제출 전"
    submit vc-a team-a a-high-1 2 8 vc-high
    sleep 60
    snapshot "high 제출 60s 후"
    sleep 120
    snapshot "high 제출 180s 후"
    echo "Evict 이벤트:"
    echo '```'
    kubectl get events -n vc-a --field-selector reason=Evict -o custom-columns=OBJ:.involvedObject.name,MSG:.message 2>/dev/null | tail -4
    kubectl get events -n vc-a -o custom-columns=REASON:.reason,OBJ:.involvedObject.name,MSG:.message | grep -iE "preempt|evict" | tail -4 || true
    echo '```'
  } | tee "$OUT/v2-priority-preemption.md"
  clean
}

v3() {  # Queue 간 빌려 쓰기와 회수
  clean
  {
    echo "## V3. Queue 간 빌려 쓰기와 회수 (capacity 플러그인, reclaim action)"
    echo
    echo "B, C가 비어 있을 때 A가 16 GPU Job 4개(64 GPU)를 제출한다. 이어서 B가 16 GPU Job 1개를 제출한다."
    echo
    for i in 1 2 3 4; do submit vc-a team-a a-$i 2 8 vc-normal; sleep 2; done
    sleep 45
    snapshot "A가 빌려 쓰는 상태"
    submit vc-b team-b b-1 2 8 vc-normal
    sleep 60
    snapshot "B 제출 60s 후 (A가 빌린 GPU 회수)"
    sleep 120
    snapshot "B 제출 180s 후"
  } | tee "$OUT/v3-borrow-reclaim.md"
  clean
}

v4() {  # 공정 분배: C가 비운 16 GPU를 A, B가 경쟁
  clean
  {
    echo "## V4. 공정 분배"
    echo
    echo "C는 비어 있고, A가 GPU 8짜리 짧은 Job(Pod 1개, 90초) 12개를 먼저 제출하고 30초 뒤 B가 12개를 제출한다."
    echo
    for i in $(seq 1 12); do submit vc-a team-a a-$i 1 8 vc-normal 90 & done; wait
    sleep 30
    for i in $(seq 1 12); do submit vc-b team-b b-$i 1 8 vc-normal 90 & done; wait
    prev=0
    for t in 30 120 240; do
      sleep $(( t - prev )); prev=$t
      snapshot "B 제출 ${t}s 후"
    done
  } | tee "$OUT/v4-fair-sharing.md"
  clean
}

v5() {  # 실제 노드 부족: Pod 단위 gang
  clean
  {
    echo "## V5. 실제 노드가 부족한 경우 (노드 1대 cordon, 실제 GPU 56)"
    echo
    echo "A가 Pod 8 x GPU 8 = 64 GPU Job을 제출한다. Volcano gang은 8개를 모두 배치할 수 없으면 하나도 bind하지 않아야 한다."
    echo
    victim=$(kubectl get nodes -l role=fake-gpu -o name | head -1)
    kubectl cordon "$victim" >/dev/null && echo "cordon: $victim"
    echo
    submit vc-a team-a big-1 8 8 vc-normal 600
    sleep 60
    snapshot "60s 후"
    echo '```'
    kubectl -n vc-a get events --field-selector involvedObject.kind=PodGroup -o custom-columns=REASON:.reason,MSG:.message | tail -3
    echo '```'
    kubectl uncordon "$victim" >/dev/null && echo "uncordon: $victim"
    sleep 30
    snapshot "uncordon 30s 후: 8개 모두 Running이어야 함"
  } | tee "$OUT/v5-gang-node-shortage.md"
  clean
}

n1() {  # 실행 중 노드 장애 (Kueue S8과 같은 절차)
  clean
  {
    echo "## N1. 실행 중 노드 장애 (drain) - Volcano"
    echo
    echo "Pod 8 x GPU 8 Job(backoffLimit 6, gang minMember 8)이 Running일 때 노드 1대를 drain한다. 대체 Pod는 놓을 자리가 없다."
    echo "Kueue(S8)는 Workload 전체를 evict하고 노드가 복구될 때까지 재admission을 보류했다. 여기서는 남은 Pod 7개가 GPU를 붙잡고 있는지 본다."
    echo
    BACKOFF_LIMIT=6 submit vc-a team-a big-1 8 8 vc-normal 900
    sleep 40
    snapshot "drain 전"
    victim=$(kubectl -n vc-a get pods -l job-name=big-1 -o jsonpath='{.items[0].spec.nodeName}')
    [[ -z "$victim" ]] && { echo "Running Pod 없음, 중단"; return; }
    echo "drain: $victim ($(date -u +%T))"
    kubectl drain "$victim" --ignore-daemonsets --delete-emptydir-data --force --grace-period=1 --pod-selector=job-name=big-1 >/dev/null 2>&1 || true
    sleep 30
    snapshot "drain 30s 후"
    sleep 60
    snapshot "drain 90s 후: 남은 Pod가 GPU를 계속 붙잡고 있는가"
    echo '```'
    kubectl -n vc-a get events --sort-by=.lastTimestamp -o custom-columns=REASON:.reason,OBJ:.involvedObject.name,MSG:.message | grep -v -E "Pulled|Created|Started|Scheduled" | tail -8 | cut -c1-220
    echo '```'
    kubectl uncordon "$victim" >/dev/null && echo "uncordon: $victim ($(date -u +%T))"
    sleep 60
    snapshot "uncordon 60s 후"
  } | tee "$OUT/n1-node-failure.md"
  clean
}

v9() {  # 실행 중 우선순위 올리기: PodGroup priorityClassName 변경이 선점에 반영되는가
  clean
  {
    echo "## V9. 실행 중 우선순위 올리기 (Volcano)"
    echo
    echo "B, C가 deserved를 채우고 A가 vc-low 2개로 32를 채운 뒤 vc-low 1개(a-3)를 더 제출한다(자리가 없어 Pending)."
    echo "a-3의 PodGroup \`spec.priorityClassName\`을 vc-high로 바꾼다. Pod의 \`spec.priority\`는 바꿀 수 없으므로 PodGroup만 바꾼다."
    echo
    BACKOFF_LIMIT=6 submit vc-b team-b b-1 2 8 vc-normal; BACKOFF_LIMIT=6 submit vc-c team-c c-1 2 8 vc-normal
    BACKOFF_LIMIT=6 submit vc-a team-a a-1 2 8 vc-low; BACKOFF_LIMIT=6 submit vc-a team-a a-2 2 8 vc-low
    sleep 40
    BACKOFF_LIMIT=6 submit vc-a team-a a-3 2 8 vc-low
    sleep 30
    snapshot "변경 전: a-3 Pending"
    echo "kubectl patch podgroup a-3 spec.priorityClassName=vc-high ($(date -u +%T))"
    kubectl -n vc-a patch podgroups.scheduling.volcano.sh a-3 --type=merge -p '{"spec":{"priorityClassName":"vc-high"}}' 2>&1 | sed 's/^/    /'
    sleep 15
    echo "15초 뒤 PodGroup priorityClassName: $(kubectl -n vc-a get podgroups.scheduling.volcano.sh a-3 -o jsonpath='{.spec.priorityClassName}')"
    sleep 60
    snapshot "변경 75초 후: a-3이 a-1 또는 a-2를 선점했는가"
    sleep 60
    snapshot "변경 135초 후"
    echo '```'
    kubectl get events -n vc-a --sort-by=.lastTimestamp -o custom-columns=REASON:.reason,OBJ:.involvedObject.name,MSG:.message | grep -iE "evict|preempt" | tail -4 | cut -c1-200
    echo '```'
  } | tee "$OUT/v9-priority-raise.md"
  clean
}

v11() {  # 마감 시각 기반 우선순위 올리기 controller (BACKEND=volcano)
  clean
  {
    echo "## V11. 마감 시각 기반 우선순위 올리기 controller (Volcano)"
    echo
    echo "B, C가 deserved를 채우고 A가 vc-low 2개로 32를 채운다. A가 vc-low Job 2개를 더 제출한다(자리가 없어 Pending)."
    echo "- a-urgent: annotation example.com/deadline = 지금 + 5분"
    echo "- a-later: annotation example.com/deadline = 지금 + 5일"
    echo "controller(BACKEND=volcano, HIGH_WITHIN=600초)가 a-urgent의 PodGroup만 vc-high로 올려야 하고, 그 결과 a-1 또는 a-2가 선점되어야 한다."
    echo
    BACKOFF_LIMIT=6 submit vc-b team-b b-1 2 8 vc-normal; BACKOFF_LIMIT=6 submit vc-c team-c c-1 2 8 vc-normal
    BACKOFF_LIMIT=6 submit vc-a team-a a-1 2 8 vc-low; BACKOFF_LIMIT=6 submit vc-a team-a a-2 2 8 vc-low
    sleep 40
    BACKOFF_LIMIT=6 submit vc-a team-a a-urgent 2 8 vc-low; BACKOFF_LIMIT=6 submit vc-a team-a a-later 2 8 vc-low
    kubectl -n vc-a annotate job a-urgent example.com/deadline="$(date -u -d '+5 min' +%FT%TZ)" >/dev/null
    kubectl -n vc-a annotate job a-later example.com/deadline="$(date -u -d '+5 day' +%FT%TZ)" >/dev/null
    sleep 30
    snapshot "controller 실행 전"
    echo '```'
    BACKEND=volcano HIGH_WITHIN=600 NORMAL_WITHIN=3600 ONCE=1 ./scripts/deadline-priority-controller.sh
    echo '```'
    sleep 75
    snapshot "controller 실행 75초 후: a-urgent가 vc-high로 Running, a-later는 vc-low로 Pending이어야 함"
    echo '```'
    kubectl get events -n vc-a --sort-by=.lastTimestamp -o custom-columns=REASON:.reason,OBJ:.involvedObject.name,MSG:.message | grep -iE "evict|preempt" | tail -6 | cut -c1-200
    echo '```'
  } | tee "$OUT/v11-deadline-controller.md"
  clean
}

case "${1:-}" in
  install|uninstall|clean|v0|v2|v3|v4|v5|n1|v9|v11) "$1" ;;
  all) for s in v0 v2 v3 v4 v5; do "$s"; done ;;
  *) echo "usage: $0 <install|v0|v2|v3|v4|v5|all|clean|uninstall>"; exit 1 ;;
esac
