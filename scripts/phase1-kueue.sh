#!/usr/bin/env bash
# Phase 1: Kueue 기능 테스트 (fake-gpu 노드 8대 x GPU 8 = 64 GPU)
#
# 큐 구성 (manifests/kueue/02-team-*.yaml): cohort gpu-pool
#   cq-team-a: GPU 32,  cq-team-b: GPU 16,  cq-team-c: GPU 16
#
# 사용법: scripts/phase1-kueue.sh <s1|s2|s3|s4|s5|s6|all>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=results/phase1
mkdir -p "$OUT"

TEAMS="team-a team-b team-c team-x"

clean() {
  for ns in $TEAMS; do
    kubectl -n "$ns" delete job,svc -l app.kubernetes.io/part-of=gpu-sched-test --ignore-not-found --wait=true >/dev/null 2>&1 || true
  done
  # Pod가 완전히 사라질 때까지 대기
  for ns in $TEAMS; do
    kubectl -n "$ns" wait --for=delete pod -l job-name --timeout=120s >/dev/null 2>&1 || true
  done
}

# submit <team> <name> <replicas> <gpu> <priority> [duration] [extra env...]
submit() {
  local team=$1 name=$2 replicas=$3 gpu=$4 prio=$5 dur=${6:-900}
  shift 6 || shift $#
  env BACKOFF_LIMIT="${BACKOFF_LIMIT:-0}" NAME="$name" NS="$team" QUEUE="lq-$team" PRIORITY="$prio" REPLICAS="$replicas" GPU="$gpu" DURATION="$dur" "$@" \
    ./scripts/gen-dist-job.sh | kubectl create -f - >/dev/null
  echo "$(date -u +%T) submitted $team/$name replicas=$replicas gpu/pod=$gpu prio=$prio"
}

cq_usage() {
  kubectl get clusterqueues -o json | jq -r '
    ["CLUSTERQUEUE","GPU_USED","GPU_BORROWED","PENDING","ADMITTED"],
    (.items[] | [ .metadata.name,
      ([.status.flavorsUsage[]?.resources[]? | select(.name=="nvidia.com/gpu") | .total] | first // "0"),
      ([.status.flavorsUsage[]?.resources[]? | select(.name=="nvidia.com/gpu") | .borrowed] | first // "0"),
      (.status.pendingWorkloads // 0), (.status.admittedWorkloads // 0) ])
    | @tsv' | column -t
}

snapshot() {
  local title=$1
  echo "### $(date -u +%FT%TZ) $title"
  echo
  echo '```'
  cq_usage
  echo
  kubectl get workloads -A -o json | jq -r '
    ["NAMESPACE","WORKLOAD","PRIORITY","STATE","REASON"],
    (.items | sort_by(.metadata.namespace, .metadata.creationTimestamp)[] |
      ( [.status.conditions[]? | select(.status=="True") | .type] ) as $t |
      [ .metadata.namespace, .metadata.name,
        (.spec.priorityClassRef.name // .spec.priorityClassName // "-"),
        (if ($t|index("Finished")) then "Finished"
         elif ($t|index("Admitted")) then "Admitted"
         elif ($t|index("Evicted")) then "Evicted"
         elif ($t|index("QuotaReserved")) then "QuotaReserved"
         else "Pending" end),
        ([.status.conditions[]? | select(.type=="Evicted" or .type=="Preempted" or .type=="QuotaReserved") | "\(.type)=\(.status):\(.reason)"] | join(","))
      ]) | @tsv' | column -t -s $'\t'
  echo '```'
  echo
}

pods_by_node() {
  kubectl get pods -A -l job-name -o json | jq -r '
    ["NAMESPACE","POD","PHASE","NODE"],
    (.items[] | [.metadata.namespace, .metadata.name, .status.phase, (.spec.nodeName // "-")]) | @tsv' |
    column -t
}

node_topology() {
  kubectl get nodes -l role=fake-gpu -o json | jq -r '
    .items[] | "\(.metadata.name) \(.metadata.labels["topology.example.com/block"]) \(.metadata.labels["topology.example.com/rack"])"'
}

# ---------------------------------------------------------------------------
s1() {  # 쿼터: 세 팀이 동시에 쿼터의 2배를 제출
  clean
  {
    echo "## S1. ClusterQueue 쿼터"
    echo
    echo "세 팀이 동시에 자기 쿼터의 2배를 제출한다. 모두 priority=normal, Job 하나는 Pod 2 x GPU 8 = 16 GPU."
    echo
    for i in 1 2 3 4; do submit team-a a-$i 2 8 normal & done
    for i in 1 2; do submit team-b b-$i 2 8 normal & submit team-c c-$i 2 8 normal & done
    wait
    sleep 60
    snapshot "60s 후"
  } | tee "$OUT/s1-quota.md"
}

s2() {  # 같은 ClusterQueue 안에서 우선순위 선점
  clean
  {
    echo "## S2. WorkloadPriorityClass와 선점 (withinClusterQueue: LowerPriority)"
    echo
    echo "B, C가 자기 쿼터를 normal로 채워 빌려 줄 GPU가 없게 한 뒤, A가 low 2개로 쿼터 32를 채운다. 이어서 A가 high 1개(16 GPU)를 제출한다."
    echo
    submit team-b b-1 2 8 normal; submit team-c c-1 2 8 normal
    submit team-a a-low-1 2 8 low; submit team-a a-low-2 2 8 low
    sleep 45
    snapshot "high 제출 전"
    submit team-a a-high-1 2 8 high
    sleep 60
    snapshot "high 제출 60s 후"
  } | tee "$OUT/s2-priority-preemption.md"
}

s3() {  # Cohort borrowing과 reclaim
  clean
  {
    echo "## S3. Cohort borrowing / reclaim (reclaimWithinCohort: Any)"
    echo
    echo "B, C가 비어 있을 때 A가 16 GPU Job 4개(64 GPU)를 제출해서 32 GPU를 빌려 쓴다. 이어서 B가 16 GPU Job 1개를 제출한다."
    echo
    for i in 1 2 3 4; do submit team-a a-$i 2 8 normal; sleep 2; done
    sleep 45
    snapshot "A가 빌려 쓰는 상태"
    submit team-b b-1 2 8 normal
    sleep 60
    snapshot "B 제출 60s 후 (A가 빌린 GPU 회수)"
  } | tee "$OUT/s3-borrow-reclaim.md"
}

s4() {  # Fair Sharing: C가 비운 16 GPU를 A, B가 나눠 쓰는 비율
  clean
  {
    echo "## S4. Fair Sharing"
    echo
    echo "C는 비어 있고, A와 B가 GPU 8짜리 짧은 Job(Pod 1개, 90초)을 계속 제출한다. A가 먼저 대량 제출하고 B가 30초 뒤에 제출한다."
    echo "Fair Sharing이 켜져 있으면 C의 16 GPU가 A, B 쪽으로 share 기준에 맞게 나뉘어야 한다."
    echo
    for i in $(seq 1 12); do submit team-a a-$i 1 8 normal 90 & done; wait
    sleep 30
    for i in $(seq 1 12); do submit team-b b-$i 1 8 normal 90 & done; wait
    for t in 30 120 240; do
      sleep $(( t - ${prev:-0} )); prev=$t
      snapshot "B 제출 ${t}s 후"
    done
    kubectl get clusterqueues -o json | jq -r '.items[] | "\(.metadata.name) weightedShare=\(.status.fairSharing.weightedShare // "-")"'
  } | tee "$OUT/s4-fair-sharing.md"
}

s5() {  # S0 deadlock 재현 시나리오를 Kueue로, 그리고 waitForPodsReady
  clean
  {
    echo "## S5. all-or-nothing admission과 waitForPodsReady"
    echo
    echo "### S5a. S0와 같은 Job 2개 (Pod 5 x GPU 8 = 40 GPU)를 Kueue로 제출"
    echo
    submit team-a job-a 5 8 normal 120 &
    submit team-a job-b 5 8 normal 120 &
    wait
    sleep 60
    snapshot "60s 후: 하나는 Admitted, 하나는 Pending이어야 함 (deadlock 없음)"
    pods_by_node | sed 's/^/    /'
    echo
    echo "rendezvous 로그:"
    for p in $(kubectl -n team-a get pods -l job-name=job-a -o name | head -2); do echo "    $p: $(kubectl -n team-a logs "$p" --tail=1)"; done
    echo
  } | tee "$OUT/s5-gang.md"
  clean
  {
    echo "### S5b. 쿼터는 있지만 실제 노드가 부족한 경우 (waitForPodsReady timeout=2m)"
    echo
    echo "fake-gpu 노드 1대를 cordon해서 실제 GPU는 56장만 남긴다. 쿼터(64)는 그대로다. A가 Pod 8 x GPU 8 = 64 GPU Job을 제출한다."
    echo
    victim=$(kubectl get nodes -l role=fake-gpu -o name | head -1)
    kubectl cordon "$victim" >/dev/null && echo "cordon: $victim"
    echo
    submit team-a big-1 8 8 normal 120
    sleep 60
    snapshot "60s 후"
    sleep 120
    snapshot "180s 후: timeout(2m)이 지나서 Evicted(PodsReadyTimeout) 후 재대기해야 함"
    kubectl get events -n team-a --field-selector involvedObject.kind=Workload -o custom-columns=TIME:.lastTimestamp,REASON:.reason,MSG:.message | tail -8
    kubectl uncordon "$victim" >/dev/null && echo "uncordon: $victim"
  } | tee -a "$OUT/s5-gang.md"
}

s6() {  # Topology-Aware Scheduling
  clean
  {
    echo "## S6. Topology-Aware Scheduling"
    echo
    echo "노드 토폴로지 (node block rack):"
    echo '```'; node_topology; echo '```'
    echo
    echo "- tas-rack-req: Pod 2 x GPU 8, required=rack (rack 하나 = 노드 2대 = 16 GPU에 맞음)"
    echo "- tas-block-req: Pod 4 x GPU 8, required=block (block 하나 = 노드 4대 = 32 GPU)"
    echo "- tas-rack-req-big: Pod 3 x GPU 8, required=rack (24 GPU는 rack 하나에 안 들어감 → Pending이어야 함)"
    echo "- tas-rack-pref: Pod 2 x GPU 8, preferred=rack (rack 하나에 들어감. preferred가 rack을 넘는 경우는 S6b)"
    echo
    submit team-a tas-rack-req 2 8 high 600 TAS_REQUIRED=topology.example.com/rack
    submit team-b tas-rack-req-big 3 8 high 600 TAS_REQUIRED=topology.example.com/rack
    sleep 20
    submit team-a tas-block-req 4 8 normal 600 TAS_REQUIRED=topology.example.com/block
    sleep 20
    submit team-c tas-rack-pref 2 8 normal 600 TAS_PREFERRED=topology.example.com/rack
    sleep 60
    snapshot "60s 후"
    echo "Pod 배치 (pod -> node -> block/rack):"
    echo '```'
    declare -A blk rck
    while read -r n b r; do blk[$n]=$b; rck[$n]=$r; done < <(node_topology)
    kubectl get pods -A -l job-name -o json | jq -r '.items[] | "\(.metadata.namespace)/\(.metadata.name) \(.spec.nodeName // "-")"' |
      while read -r p n; do echo "$p $n ${blk[$n]:--} ${rck[$n]:--}"; done | sort | column -t
    echo '```'
  } | tee "$OUT/s6-tas.md"
}

print_placement() {
  declare -A blk rck
  while read -r n b r; do blk[$n]=$b; rck[$n]=$r; done < <(node_topology)
  echo '```'
  kubectl get pods -A -l job-name -o json | jq -r '.items[] | "\(.metadata.namespace)/\(.metadata.name) \(.status.phase) \(.spec.nodeName // "-")"' |
    while read -r p ph n; do echo "$p $ph $n ${blk[$n]:--} ${rck[$n]:--}"; done | sort | column -t
  echo '```'
}

s5c() {  # TAS가 없는 flavor에서 waitForPodsReady
  clean
  kubectl apply -f manifests/kueue/03-notas.yaml >/dev/null
  {
    echo "### S5c. TAS가 없는 flavor에서 waitForPodsReady (timeout=2m)"
    echo
    echo "S5b에서는 TAS가 실제 노드 용량을 보고 admission을 막아서 waitForPodsReady까지 가지 않았다."
    echo "TAS가 없는 flavor(fake-gpu-notas)와 cohort 밖 ClusterQueue(cq-notas, GPU 64)로 같은 상황을 만든다."
    echo
    victim=$(kubectl get nodes -l role=fake-gpu -o name | head -1)
    kubectl cordon "$victim" >/dev/null && echo "cordon: $victim (실제 GPU 56, 쿼터 64)"
    echo
    env NAME=big-1 NS=team-x QUEUE=lq-notas PRIORITY=normal REPLICAS=8 GPU=8 DURATION=600 ./scripts/gen-dist-job.sh | kubectl create -f - >/dev/null
    echo "$(date -u +%T) submitted team-x/big-1 replicas=8 gpu/pod=8"
    sleep 60
    snapshot "60s 후: Admitted, Pod 7개 Running + 1개 Pending이어야 함"
    print_placement
    sleep 100
    snapshot "160s 후: timeout(2m) 후 Evicted(PodsReadyTimeout), Pod 삭제, 재대기해야 함"
    print_placement
    echo
    echo "Workload 이벤트:"
    echo '```'
    kubectl get events -n team-x --field-selector involvedObject.kind=Workload --sort-by=.lastTimestamp -o custom-columns=REASON:.reason,MSG:.message | tail -8
    echo '```'
    kubectl -n team-x get workloads -o json | jq -r '.items[].status.requeueState // {} | "requeueState: count=\(.count // "-") requeueAt=\(.requeueAt // "-")"'
    kubectl uncordon "$victim" >/dev/null && echo "uncordon: $victim"
  } | tee "$OUT/s5c-wait-for-pods-ready.md"
  clean
  kubectl delete -f manifests/kueue/03-notas.yaml --ignore-not-found >/dev/null
}

s6b() {  # preferred가 rack 하나를 넘는 경우
  clean
  {
    echo "## S6b. TAS preferred=rack, rack 하나(16 GPU)를 넘는 Job"
    echo
    echo "- tas-pref-3: Pod 3 x GPU 8 = 24 GPU, preferred=rack. rack 하나에 안 들어가므로 같은 block 안의 rack 2개에 나눠야 함"
    echo "- tas-pref-5: Pod 5 x GPU 8 = 40 GPU, preferred=rack. block 하나(32 GPU)도 넘으므로 block 2개에 걸쳐야 함 (남은 GPU 40)"
    echo
    submit team-a tas-pref-3 3 8 normal 600 TAS_PREFERRED=topology.example.com/rack
    sleep 20
    submit team-b tas-pref-5 5 8 normal 600 TAS_PREFERRED=topology.example.com/rack
    sleep 60
    snapshot "60s 후"
    print_placement
  } | tee "$OUT/s6b-tas-preferred.md"
  clean
}

rogue_pod() {  # Kueue를 거치지 않는 일반 GPU Pod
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

s7() {  # Kueue 밖 Pod와의 경합
  local TRIALS=${TRIALS:-3}
  {
    echo "## S7. Kueue를 거치지 않은 GPU Pod와의 경합 (TAS flavor)"
    echo
    echo "GPU 64장이 모두 비어 있을 때 Kueue Job(Pod 8 x GPU 8 = 64)을 제출하고, 바로 이어서 Kueue를 거치지 않은 일반 Pod(GPU 8)를 만든다."
    echo
    echo "| trial | Kueue Job Running | Kueue Job Pending | 일반 Pod | 결과 |"
    echo "|---|---|---|---|---|"
    for t in $(seq 1 "$TRIALS"); do
      clean; kubectl -n team-b delete pod rogue-1 --ignore-not-found --wait=true >/dev/null 2>&1
      submit team-a big-1 8 8 normal 600 >/dev/null
      rogue_pod rogue-1 >/dev/null
      sleep 40
      r=$(kubectl -n team-a get pods -l job-name=big-1 --field-selector=status.phase=Running -o name | wc -l)
      p=$(kubectl -n team-a get pods -l job-name=big-1 --field-selector=status.phase=Pending -o name | wc -l)
      rp=$(kubectl -n team-b get pod rogue-1 -o jsonpath='{.status.phase}' 2>/dev/null || echo "-")
      res="경합 없음"; [[ $p -gt 0 && "$rp" == "Running" ]] && res="**일반 Pod가 자리를 차지해 gang이 깨짐**"
      echo "| $t | $r | $p | $rp | $res |"
    done
    echo
    snapshot "마지막 trial 상태"
  } | tee "$OUT/s7-race-non-kueue-pod.md"
  clean; kubectl -n team-b delete pod rogue-1 --ignore-not-found >/dev/null 2>&1
}

s7b() {  # ValidatingAdmissionPolicy로 차단
  clean
  kubectl apply -f manifests/kueue/04-deny-gpu-without-queue.yaml >/dev/null
  trap 'kubectl delete -f manifests/kueue/04-deny-gpu-without-queue.yaml --ignore-not-found >/dev/null' RETURN
  sleep 5
  {
    echo "## S7b. ValidatingAdmissionPolicy로 Kueue 밖 GPU Pod 차단"
    echo
    echo "manifests/kueue/04-deny-gpu-without-queue.yaml 적용 후 S7과 같은 순서로 실행한다."
    echo
    submit team-a big-1 8 8 normal 600
    echo
    echo "일반 Pod 생성 시도:"
    echo '```'
    rogue_pod rogue-1 || true
    echo '```'
    sleep 40
    echo
    echo "Kueue Job Pod의 label (Kueue가 admission 때 넣는 kueue.x-k8s.io/cluster-queue-name):"
    echo '```'
    kubectl -n team-a get pods -l job-name=big-1 -o custom-columns='POD:.metadata.name,PHASE:.status.phase,CQ_LABEL:.metadata.labels.kueue\.x-k8s\.io/cluster-queue-name' | head -4
    echo '```'
    snapshot "40s 후"
  } | tee "$OUT/s7b-deny-non-kueue-gpu-pod.md"
  clean
  kubectl delete -f manifests/kueue/04-deny-gpu-without-queue.yaml --ignore-not-found >/dev/null
}

s8() {  # 실행 중 노드 장애
  clean
  {
    echo "## S8. 실행 중 노드 장애 (drain), waitForPodsReady recoveryTimeout=1m"
    echo
    echo "Pod 8 x GPU 8 Job(backoffLimit 6)이 Running일 때 노드 1대를 drain한다. 대체 Pod는 놓을 자리가 없다."
    echo
    BACKOFF_LIMIT=6 submit team-a big-1 8 8 normal 900
    sleep 40
    snapshot "drain 전"
    victim=$(kubectl -n team-a get pods -l job-name=big-1 -o jsonpath='{.items[0].spec.nodeName}' 2>/dev/null || true)
    [[ -z "$victim" ]] && { echo "Pod가 없어 중단"; return 1; }
    echo "drain: $victim ($(date -u +%T))"
    kubectl drain "$victim" --ignore-daemonsets --delete-emptydir-data --force --grace-period=1 --pod-selector=job-name=big-1 >/dev/null 2>&1 || true
    sleep 30
    snapshot "drain 30s 후: Pod 1개가 Pending이어야 함"
    sleep 60
    snapshot "drain 90s 후: recoveryTimeout(1m)으로 Workload 전체가 evict되고, TAS가 노드 부족으로 재admission을 막아야 함"
    kubectl get events -n team-a --field-selector involvedObject.kind=Workload --sort-by=.lastTimestamp -o custom-columns=REASON:.reason,MSG:.message | tail -6
    kubectl uncordon "$victim" >/dev/null && echo "uncordon: $victim ($(date -u +%T))"
    sleep 60
    snapshot "uncordon 60s 후: 다시 admit되어 8개 Running이어야 함"
  } | tee "$OUT/s8-node-failure.md"
  clean
}

wl_prio() {
  kubectl get workloads -n team-a -o json | jq -r '
    ["WORKLOAD","PRIORITY_CLASS","PRIORITY"],
    (.items[] | [.metadata.name, (.spec.priorityClassRef.name // .spec.priorityClassName // "-"), (.spec.priority // "-")]) | @tsv' | column -t
}

s9() {  # 실행 중 priority-class label 변경 (외부 controller가 우선순위를 바꾸는 경우)
  clean
  {
    echo "## S9. Job의 kueue.x-k8s.io/priority-class label 변경"
    echo
    echo "B, C가 자기 쿼터를 채워 빌려 줄 GPU가 없게 한다. A가 normal 2개(각 16 GPU)로 쿼터 32를 채우고 normal 1개를 더 제출해 Pending으로 둔다."
    echo "이후 Pending Job의 label만 high로 바꾼다. 외부 controller(데드라인, 사용량 기반)가 우선순위를 바꾸는 방식을 흉내 낸 것이다."
    echo
    submit team-b b-1 2 8 normal; submit team-c c-1 2 8 normal
    submit team-a a-1 2 8 normal; submit team-a a-2 2 8 normal
    sleep 30
    submit team-a a-3 2 8 normal
    sleep 30
    snapshot "label 변경 전: a-3 Pending"
    echo '```'; wl_prio; echo '```'
    echo
    echo "$(date -u +%T) kubectl label job a-3 kueue.x-k8s.io/priority-class=high --overwrite"
    kubectl -n team-a label job a-3 kueue.x-k8s.io/priority-class=high --overwrite >/dev/null
    sleep 60
    snapshot "label 변경 60s 후: a-3이 a-1 또는 a-2를 선점해야 함"
    echo '```'; wl_prio; echo '```'
    echo
    echo "반대 방향: Admitted Job a-3을 low로 내리고 normal Job a-4를 제출한다."
    echo
    kubectl -n team-a label job a-3 kueue.x-k8s.io/priority-class=low --overwrite >/dev/null
    echo "$(date -u +%T) a-3 → low"
    submit team-a a-4 2 8 normal
    sleep 60
    snapshot "a-3 low 변경 + a-4 제출 60s 후: a-4가 a-3을 선점해야 함"
    echo '```'; wl_prio; echo '```'
    kubectl get events -n team-a --field-selector involvedObject.kind=Workload --sort-by=.lastTimestamp -o custom-columns=REASON:.reason,MSG:.message | grep -i -E "preempt|priority" | tail -6
  } | tee "$OUT/s9-priority-label-change.md"
  clean
}

kueue_gates() {  # kueue_gates on|off : alpha 선점 feature gate
  if [[ $1 == on ]]; then
    helm upgrade kueue oci://registry.k8s.io/kueue/charts/kueue --version 0.21.2 -n kueue-system --reuse-values --set enableAlphaAPIs=true \
      --set 'controllerManager.featureGates[0].name=ConfigurablePreemptions' --set 'controllerManager.featureGates[0].enabled=true' \
      --set 'controllerManager.featureGates[1].name=ConfigurablePreemptionLimits' --set 'controllerManager.featureGates[1].enabled=true' >/dev/null
  else
    helm upgrade kueue oci://registry.k8s.io/kueue/charts/kueue --version 0.21.2 -n kueue-system --reuse-values --set enableAlphaAPIs=false \
      --set-json 'controllerManager.featureGates=[]' >/dev/null
  fi
  kubectl -n kueue-system rollout status deploy/kueue-controller-manager --timeout=180s >/dev/null
  [[ $1 == on ]] && kubectl wait --for=condition=Established crd/preemptionconfigs.kueue.x-k8s.io crd/preemptionlimits.kueue.x-k8s.io --timeout=60s >/dev/null
  sleep 20
}

s10_setup() {  # cq-team-a: classical 팀 내 선점을 끄고 PreemptionConfig만 사용
  kubectl patch clusterqueue cq-team-a --type=merge -p '{"spec":{"preemption":{"withinClusterQueue":"Never"}}}' >/dev/null
  kubectl apply -f manifests/kueue-alpha/preemption-config.yaml >/dev/null
  kubectl annotate clusterqueue cq-team-a kueue.x-k8s.io/preemption-config-name=min-exec-120s --overwrite >/dev/null
}

s10_teardown() {
  kubectl annotate clusterqueue cq-team-a kueue.x-k8s.io/preemption-config-name- >/dev/null 2>&1 || true
  kubectl delete -f manifests/kueue-alpha/preemption-limit.yaml --ignore-not-found >/dev/null 2>&1 || true
  kubectl delete -f manifests/kueue-alpha/preemption-config.yaml --ignore-not-found >/dev/null 2>&1 || true
  kubectl apply -f manifests/kueue/02-team-a.yaml >/dev/null
}

wl_events() {
  kubectl get events -n team-a --field-selector involvedObject.kind=Workload --sort-by=.lastTimestamp \
    -o custom-columns=TIME:.lastTimestamp,REASON:.reason,OBJ:.involvedObject.name,MSG:.message | grep -E "Preempt|TIME" | cut -c1-260 | tail -${1:-8}
}

s10() {  # alpha PreemptionConfig(최소 실행 시간) + PreemptionLimit(선점 빈도)
  clean
  kueue_gates on
  trap 'trap - RETURN; s10_teardown; kueue_gates off' RETURN
  s10_setup
  {
    echo "## S10. alpha PreemptionConfig / PreemptionLimit (Kueue v0.21.2)"
    echo
    echo "feature gate \`ConfigurablePreemptions\`, \`ConfigurablePreemptionLimits\`를 켜고 cq-team-a에 [PreemptionConfig](../../manifests/kueue-alpha/preemption-config.yaml)를 연결한다."
    echo "classical 팀 내 선점(\`withinClusterQueue\`)은 Never로 끄고, **실행 시간 120초 이상인 낮은 우선순위 Workload만** 선점 후보가 되게 한다."
    echo
    echo "### S10a. 최소 실행 시간 보장"
    echo
    echo "B, C가 자기 쿼터를 채운다. A가 low Job a-old를 먼저 실행하고 150초 뒤 low Job a-new를 실행해 쿼터 32를 채운다."
    echo "high Job을 제출하면 classical 선점은 보통 **가장 최근에 시작한** a-new를 고르지만, 이 설정에서는 120초가 안 된 a-new는 보호되고 a-old가 선점되어야 한다."
    echo
    submit team-b b-1 2 8 normal; submit team-c c-1 2 8 normal
    submit team-a a-old 2 8 low
    sleep 150
    submit team-a a-new 2 8 low
    sleep 15
    snapshot "high 제출 전 (a-old 약 165초, a-new 약 15초 실행)"
    submit team-a a-high-1 2 8 high
    sleep 40
    snapshot "a-high-1 제출 40s 후: a-old가 선점되어야 함"
    submit team-a a-high-2 2 8 high
    sleep 30
    snapshot "a-high-2 제출 30s 후: a-new는 아직 120초 미만이라 a-high-2는 Pending이어야 함"
    sleep 90
    snapshot "a-high-2 제출 120s 후: a-new가 120초를 넘겨 선점되어야 함"
    echo '```'; wl_events 10; echo '```'
  } | tee "$OUT/s10a-min-exec-time.md"
  clean
  kubectl apply -f manifests/kueue-alpha/preemption-limit.yaml >/dev/null
  {
    echo "## S10b. PreemptionLimit: 300초에 선점 1회"
    echo
    echo "S10a 설정에 [PreemptionLimit](../../manifests/kueue-alpha/preemption-limit.yaml)(Global, limit 1, windowSeconds 300)를 추가한다."
    echo "A가 low 2개로 쿼터를 채우고 130초 기다린 뒤(둘 다 선점 후보) high 2개를 동시에 제출한다. 처음에는 1개만 선점되어야 한다."
    echo
    submit team-b b-1 2 8 normal; submit team-c c-1 2 8 normal
    submit team-a a-low-1 2 8 low; submit team-a a-low-2 2 8 low
    sleep 130
    submit team-a a-high-1 2 8 high; submit team-a a-high-2 2 8 high
    sleep 60
    snapshot "high 2개 제출 60s 후: 선점 1회만"
    kubectl get preemptionlimits.kueue.x-k8s.io one-per-5min -o jsonpath='{.status}' | jq -c . 2>/dev/null; echo
    sleep 270
    snapshot "high 2개 제출 330s 후: window가 지나 두 번째 선점"
    echo '```'; wl_events 10; echo '```'
  } | tee "$OUT/s10b-preemption-limit.md"
  clean
}

s11() {  # 마감 시각 기반 우선순위 올리기 controller (scripts/deadline-priority-controller.sh)
  clean
  {
    echo "## S11. 마감 시각 기반 우선순위 올리기 controller (Kueue)"
    echo
    echo "B, C가 자기 쿼터를 채우고 A가 normal 2개로 쿼터 32를 채운다. A가 normal Job 2개를 더 제출한다."
    echo "- a-urgent: annotation example.com/deadline = 지금 + 5분"
    echo "- a-later: annotation example.com/deadline = 지금 + 5일"
    echo "controller(HIGH_WITHIN=600초)가 a-urgent만 high로 올려야 하고, 그 결과 a-1 또는 a-2가 선점되어야 한다."
    echo
    submit team-b b-1 2 8 normal; submit team-c c-1 2 8 normal
    submit team-a a-1 2 8 normal; submit team-a a-2 2 8 normal
    sleep 30
    submit team-a a-urgent 2 8 normal; submit team-a a-later 2 8 normal
    kubectl -n team-a annotate job a-urgent example.com/deadline="$(date -u -d '+5 min' +%FT%TZ)" >/dev/null
    kubectl -n team-a annotate job a-later example.com/deadline="$(date -u -d '+5 day' +%FT%TZ)" >/dev/null
    sleep 20
    snapshot "controller 실행 전"
    echo '```'
    BACKEND=kueue HIGH_WITHIN=600 NORMAL_WITHIN=3600 ONCE=1 ./scripts/deadline-priority-controller.sh
    echo '```'
    sleep 60
    snapshot "controller 실행 60s 후: a-urgent가 high로 Admitted, a-later는 normal로 Pending이어야 함"
    echo '```'; wl_prio; echo '```'
  } | tee "$OUT/s11-deadline-controller.md"
  clean
}

case "${1:-}" in
  s1|s2|s3|s4|s5|s5c|s6|s6b|s7|s7b|s8|s9|s10|s11) "$1" ;;
  all) for s in s1 s2 s3 s4 s5 s5c s6 s6b; do "$s"; done; clean ;;
  clean) clean ;;
  *) echo "usage: $0 <s1..s8|s5c|s6b|s7b|all|clean>"; exit 1 ;;
esac
