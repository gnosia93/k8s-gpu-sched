#!/usr/bin/env bash
# Phase 2-3: Kueue admission + Volcano Pod 단위 gang 조합
#
#   Kueue: 쿼터, 우선순위, 선점, TAS (Phase 1과 같은 ClusterQueue)
#   Volcano: schedulerName=volcano, PodGroup minMember로 Pod 단위 gang bind만 담당
#            (preempt/reclaim action 끔, 제한 없는 Queue 하나: manifests/kueue-volcano/)
#
# 사용법: scripts/phase2-kueue-volcano.sh <install|kv1|kv2|kv3|kv4|all|uninstall>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=results/phase2-kueue-volcano
mkdir -p "$OUT"

install() {
  helm repo add volcano-sh https://volcano-sh.github.io/helm-charts >/dev/null 2>&1 || true
  helm upgrade --install volcano volcano-sh/volcano --version 1.16.1 \
    -n volcano-system --create-namespace -f manifests/kueue-volcano/volcano-values.yaml --wait --timeout 5m
  kubectl apply -f manifests/kueue-volcano/volcano-queue.yaml
  kubectl get queues.scheduling.volcano.sh
}

uninstall() {
  clean
  kubectl delete -f manifests/kueue-volcano/volcano-queue.yaml --ignore-not-found
  helm uninstall volcano -n volcano-system || true
}

clean() {
  for ns in team-a team-b team-c team-x; do
    kubectl -n "$ns" delete job,svc,podgroups.scheduling.volcano.sh -l app.kubernetes.io/part-of=gpu-sched-test --ignore-not-found --wait=true >/dev/null 2>&1 || true
    kubectl -n "$ns" delete pod -l app=rogue --ignore-not-found >/dev/null 2>&1 || true
    kubectl -n "$ns" wait --for=delete pod -l job-name --timeout=120s >/dev/null 2>&1 || true
  done
}

# submit <ns> <localqueue> <name> <replicas> <gpu> <kueue-priority> [duration] [extra env...]
submit() {
  local ns=$1 lq=$2 name=$3 replicas=$4 gpu=$5 prio=$6 dur=${7:-900}
  shift 7 || shift $#
  cat <<YAML | kubectl create -f - >/dev/null
apiVersion: scheduling.volcano.sh/v1beta1
kind: PodGroup
metadata:
  name: ${name}
  namespace: ${ns}
  labels: {app.kubernetes.io/part-of: gpu-sched-test}
spec:
  minMember: ${replicas}
  queue: kueue-admitted
  minResources:
    nvidia.com/gpu: "$(( replicas * gpu ))"
YAML
  env BACKOFF_LIMIT=6 NAME="$name" NS="$ns" QUEUE="$lq" PRIORITY="$prio" REPLICAS="$replicas" GPU="$gpu" DURATION="$dur" \
    SCHEDULER=volcano POD_ANNOTATIONS="scheduling.k8s.io/group-name: ${name}" "$@" \
    ./scripts/gen-dist-job.sh | kubectl create -f - >/dev/null
  echo "$(date -u +%T) submitted $ns/$name lq=$lq replicas=$replicas gpu/pod=$gpu prio=$prio (scheduler=volcano)"
}

rogue_pod() {
cat <<YAML | kubectl create -f - 2>&1
apiVersion: v1
kind: Pod
metadata:
  name: $1
  namespace: team-b
  labels: {app.kubernetes.io/part-of: gpu-sched-test, app: rogue}
spec:
  restartPolicy: Never
  terminationGracePeriodSeconds: 1
  tolerations: [{key: role, operator: Equal, value: fake-gpu, effect: NoSchedule}]
  nodeSelector: {role: fake-gpu}
  containers:
  - name: c
    image: public.ecr.aws/docker/library/busybox:1.36
    command: ["sleep", "600"]
    resources: {requests: {cpu: 10m, nvidia.com/gpu: 8}, limits: {nvidia.com/gpu: 8}}
YAML
}

snapshot() {
  echo "### $(date -u +%FT%TZ) $1"
  echo
  echo '```'
  kubectl get workloads -A -o json | jq -r '
    ["NAMESPACE","WORKLOAD","STATE","CONDITIONS"],
    (.items | map(select(.metadata.namespace|test("^team-"))) | sort_by(.metadata.namespace,.metadata.creationTimestamp)[] |
      ([.status.conditions[]? | select(.status=="True") | .type]) as $t |
      [.metadata.namespace, .metadata.name,
       (if ($t|index("Finished")) then "Finished" elif ($t|index("Admitted")) then "Admitted" elif ($t|index("Evicted")) then "Evicted" else "Pending" end),
       ([.status.conditions[]? | select(.type=="Evicted" or .type=="Preempted" or .type=="QuotaReserved" or .type=="PodsReady") | "\(.type)=\(.status):\(.reason)"] | join(","))]) | @tsv' | column -t -s $'\t'
  echo
  kubectl get podgroups.scheduling.volcano.sh -A -l app.kubernetes.io/part-of=gpu-sched-test -o json | jq -r '
    ["PODGROUP","PHASE","RUNNING","MIN","LAST_CONDITION"],
    (.items[] | ["\(.metadata.namespace)/\(.metadata.name)", (.status.phase // "-"), (.status.running // 0), .spec.minMember,
      ((.status.conditions // []) | last | if . then "\(.type):\(.reason // "")" else "-" end)]) | @tsv' | column -t
  echo
  kubectl get pods -A -l job-name -o json | jq -r '
    [.items[] | select(.metadata.namespace|test("^team-")) | {j: "\(.metadata.namespace)/\(.metadata.labels["job-name"])", p: .status.phase, g: ((.spec.schedulingGates // []) | length)}] |
    group_by(.j)[] | "\(.[0].j): " + ([group_by(.p)[] | "\(.[0].p)=\(length)"] | join(" ")) + (if (map(.g)|add) > 0 then " (scheduling gate 남음: \(map(.g)|add))" else "" end)'
  kubectl -n team-b get pod -l app=rogue --no-headers 2>/dev/null | awk '{print "rogue pod: "$1" "$3}'
  echo '```'
  echo
}

kv1() {  # TAS 없는 flavor + 노드 부족
  clean
  kubectl apply -f manifests/kueue/03-notas.yaml >/dev/null
  {
    echo "## KV1. 노드 부족 + TAS 없는 Kueue flavor (S5c와 같은 조건)"
    echo
    victim=$(kubectl get nodes -l role=fake-gpu -o name | head -1)
    kubectl cordon "$victim" >/dev/null && echo "cordon: $victim (실제 GPU 56, 쿼터 64)"
    echo
    submit team-x lq-notas big-1 8 8 normal 600
    sleep 60
    snapshot "60s 후: Kueue는 Admitted, Volcano는 하나도 bind하지 않아야 함 (Running 0)"
    sleep 100
    snapshot "160s 후: waitForPodsReady timeout 후 처리"
    kubectl get events -n team-x --field-selector involvedObject.kind=Workload --sort-by=.lastTimestamp -o custom-columns=REASON:.reason,MSG:.message | tail -5
    kubectl uncordon "$victim" >/dev/null && echo "uncordon: $victim"
  } | tee "$OUT/kv1-node-shortage-no-tas.md"
  clean
  kubectl delete -f manifests/kueue/03-notas.yaml --ignore-not-found >/dev/null
}

kv2() {  # Kueue 밖 Pod와의 경합
  {
    echo "## KV2. Kueue를 거치지 않은 GPU Pod와의 경합 (S7과 같은 조건, TAS flavor)"
    echo
    echo "| trial | Kueue Job Running | Kueue Job Pending | 일반 Pod | 결과 |"
    echo "|---|---|---|---|---|"
    for t in 1 2 3; do
      clean
      submit team-a lq-team-a big-1 8 8 normal 600 >/dev/null
      rogue_pod rogue-1 >/dev/null
      sleep 40
      r=$(kubectl -n team-a get pods -l job-name=big-1 --field-selector=status.phase=Running -o name | wc -l)
      p=$(kubectl -n team-a get pods -l job-name=big-1 --field-selector=status.phase=Pending -o name | wc -l)
      rp=$(kubectl -n team-b get pod rogue-1 -o jsonpath='{.status.phase}' 2>/dev/null || echo "-")
      if [[ $r -gt 0 && $r -lt 8 ]]; then res="**일부만 bind (gang 깨짐)**"
      elif [[ $r -eq 0 && "$rp" == "Running" ]]; then res="일반 Pod가 먼저 들어가서 Volcano가 bind 보류 (낭비 없음)"
      else res="Kueue Job 전체 Running"; fi
      echo "| $t | $r | $p | $rp | $res |"
    done
    echo
    snapshot "마지막 trial 상태"
  } | tee "$OUT/kv2-race-non-kueue-pod.md"
  clean
}

kv3() {  # Kueue 선점 + Volcano
  clean
  {
    echo "## KV3. Kueue 선점(S2)과 회수(S3)를 Volcano Pod로"
    echo
    submit team-b lq-team-b b-1 2 8 normal; submit team-c lq-team-c c-1 2 8 normal
    submit team-a lq-team-a a-low-1 2 8 low; submit team-a lq-team-a a-low-2 2 8 low
    sleep 45
    snapshot "high 제출 전"
    submit team-a lq-team-a a-high-1 2 8 high
    sleep 60
    snapshot "high 제출 60s 후: Kueue가 low 하나를 suspend, Volcano는 선점하지 않음"
  } | tee "$OUT/kv3-kueue-preemption.md"
  clean
}

kv4() {  # Kueue TAS + Volcano
  clean
  {
    echo "## KV4. Kueue TAS(required=rack) + Volcano"
    echo
    submit team-a lq-team-a tas-rack 2 8 normal 600 TAS_REQUIRED=topology.example.com/rack
    submit team-b lq-team-b tas-block 4 8 normal 600 TAS_REQUIRED=topology.example.com/block
    sleep 60
    snapshot "60s 후"
    echo "Pod 배치:"
    echo '```'
    kubectl get pods -A -l job-name -o json | jq -r '.items[] | select(.metadata.namespace|test("^team-")) | "\(.metadata.namespace)/\(.metadata.name) \(.status.phase) \(.spec.nodeName // "-") sched=\(.spec.schedulerName) nodeSelector=\(.spec.nodeSelector|tostring)"' | sort
    echo
    kubectl get nodes -l role=fake-gpu -o json | jq -r '.items[] | "\(.metadata.name) \(.metadata.labels["topology.example.com/block"]) \(.metadata.labels["topology.example.com/rack"])"'
    echo '```'
  } | tee "$OUT/kv4-tas-with-volcano.md"
  clean
}

case "${1:-}" in
  install|uninstall|clean|kv1|kv2|kv3|kv4) "$1" ;;
  all) for s in kv1 kv2 kv3 kv4; do "$s"; done ;;
  *) echo "usage: $0 <install|kv1|kv2|kv3|kv4|all|uninstall>"; exit 1 ;;
esac
