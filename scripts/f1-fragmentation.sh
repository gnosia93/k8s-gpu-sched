#!/usr/bin/env bash
# F1: GPU fragmentation 비교 (fake-gpu 노드 8대 x GPU 8 = 64 GPU)
#
# 1) 단일 Pod Job 24개(GPU 1,2,4,1 반복 = 48 GPU)를 순서대로 제출한다.
# 2) GPU 8장이 통째로 빈 노드 수를 센다. 남은 16 GPU가 노드 2대에 모여 있으면 2, 흩어져 있으면 0~1.
# 3) GPU 8장짜리 단일 Pod Job 2개를 제출하고 Running 여부를 본다.
#
# 사용법: scripts/f1-fragmentation.sh <kueue-tas|kueue-notas|volcano|kai|clean>
#   kueue-tas   : Kueue TAS flavor(fake-gpu, cq-team-a). B, C 쿼터를 빌려 64까지 사용
#   kueue-notas : Kueue TAS 없는 flavor(cq-notas). 배치는 kube-scheduler 기본 점수(LeastAllocated)
#   volcano     : Volcano binpack 플러그인(manifests/volcano/values.yaml)
#   kai         : KAI Scheduler 기본 placement
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=results/f1-fragmentation
mkdir -p "$OUT"
MODE=${1:-}
SIZES=(1 2 4 1 1 2 4 1 1 2 4 1 1 2 4 1 1 2 4 1 1 2 4 1)

case "$MODE" in
  kueue-tas)   NS=team-a; ENVS=(QUEUE=lq-team-a PRIORITY=normal) ;;
  kueue-notas) NS=team-x; ENVS=(QUEUE=lq-notas PRIORITY=normal); kubectl apply -f manifests/kueue/03-notas.yaml >/dev/null ;;
  volcano)     NS=vc-a;   ENVS=(SCHEDULER=volcano PRIORITY_CLASS=vc-normal "POD_ANNOTATIONS=scheduling.volcano.sh/queue-name: team-a") ;;
  kai)         NS=kai-a;  ENVS=(SCHEDULER=kai-scheduler PRIORITY_CLASS=train); EXTRA_LABEL=$'\n''kai.scheduler/queue: team-a' ;;
  clean)       ;;
  *) echo "usage: $0 <kueue-tas|kueue-notas|volcano|kai|clean>"; exit 1 ;;
esac

clean() {
  for ns in team-a team-x vc-a kai-a; do
    kubectl -n "$ns" delete job -l f1=true --ignore-not-found --wait=true >/dev/null 2>&1 || true
    kubectl -n "$ns" get svc -o name 2>/dev/null | grep "/f1-" | xargs -r kubectl -n "$ns" delete >/dev/null 2>&1 || true
    kubectl -n "$ns" wait --for=delete pod -l f1=true --timeout=120s >/dev/null 2>&1 || true
  done
}
[[ $MODE == clean ]] && { clean; exit 0; }

submit1() {  # submit1 <name> <gpu>
  env NAME="$1" NS="$NS" REPLICAS=1 GPU="$2" DURATION=900 \
    POD_LABELS="f1: \"true\"${EXTRA_LABEL:-}" JOB_LABELS="f1: \"true\"${EXTRA_LABEL:-}" "${ENVS[@]}" ./scripts/gen-dist-job.sh |
    kubectl create -f - >/dev/null
}

free_per_node() {  # 노드별 사용 GPU와 남은 GPU
  kubectl get pods -A -o json | jq -r --argjson nodes "$(kubectl get nodes -l role=fake-gpu -o json | jq '[.items[].metadata.name]')" '
    [.items[] | select(.status.phase=="Running" or .status.phase=="Pending") | select(.spec.nodeName != null) |
      {n: .spec.nodeName, g: ([.spec.containers[].resources.requests["nvidia.com/gpu"] // "0" | tonumber] | add)}] as $p |
    ["NODE","GPU_USED","GPU_FREE"],
    ($nodes | sort[] as $n | ([$p[] | select(.n==$n) | .g] | add // 0) as $u | [$n, $u, 8-$u]) | @tsv' | column -t
}

{
  echo "## F1. fragmentation: $MODE"
  echo
  echo "단일 Pod Job 24개(GPU ${SIZES[*]}, 합계 48)를 제출한 뒤 GPU 8장짜리 Job 2개를 제출한다."
  echo
  clean
  i=0
  for g in "${SIZES[@]}"; do
    i=$((i+1)); submit1 "f1-s$(printf %02d $i)" "$g"; sleep 2
  done
  echo "$(date -u +%T) small Job 24개 제출"
  sleep 60
  echo
  echo "### small Job 배치 후 노드별 GPU"
  echo
  echo '```'
  free_per_node | tee "$OUT/.free"
  echo '```'
  full=$(awk 'NR>1 && $3==8' "$OUT/.free" | wc -l | tr -d ' ')
  running_small=$(kubectl -n "$NS" get pods -l f1=true --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l | tr -d ' ')
  echo
  echo "small Pod Running: ${running_small}/24, GPU 8장이 모두 빈 노드: **${full}대**"
  echo
  submit1 f1-big-1 8; submit1 f1-big-2 8
  echo "$(date -u +%T) GPU 8장 Job 2개 제출"
  sleep 60
  big=$(kubectl -n "$NS" get pods -l f1=true --field-selector=status.phase=Running -o name | grep -c f1-big || true)
  echo
  echo "### big Job 제출 60s 후"
  echo
  echo '```'
  free_per_node
  echo
  kubectl -n "$NS" get pods -l f1=true -o custom-columns=POD:.metadata.name,PHASE:.status.phase,NODE:.spec.nodeName | grep -E "POD|big"
  echo '```'
  echo
  echo "**결과: big Pod Running ${big}/2** (빈 GPU는 16장)"
  rm -f "$OUT/.free"
} | tee "$OUT/f1-$MODE${TAG:+-$TAG}.md"
clean
