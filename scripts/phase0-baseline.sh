#!/usr/bin/env bash
# Phase 0 / S0: 기본 kube-scheduler만으로 분산 학습 Job 2개를 동시에 제출한다.
#
# 환경: fake-gpu 노드 8대 x GPU 8 = 64 GPU
# Job: Pod 5개 x GPU 8 = 40 GPU 짜리 Job 2개 (합계 80 GPU > 64 GPU)
#
# kube-scheduler는 Pod를 하나씩 배치하므로 결과는 Pod 생성 순서에 따라 갈린다.
#   - deadlock   : 두 Job 모두 5개를 다 못 받아서 둘 다 rendezvous에서 멈춤
#   - partial    : 한 Job은 Pod를 다 받아 실행되지만, 다른 Job은 일부 Pod만 받아 GPU를 붙잡고 대기
#   - clean      : 한 Job만 Pod를 받고 다른 Job은 Pod를 하나도 못 받음 (낭비 없음)
# TRIALS번 반복해서 각 결과가 몇 번 나오는지 센다.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=results/phase0
mkdir -p "$OUT" manifests/baseline
TRIALS=${TRIALS:-5}
REPLICAS=${REPLICAS:-5}   # Job당 Pod 수
GPU=${GPU:-8}             # Pod당 GPU
TAG=${TAG:-r${REPLICAS}g${GPU}}
WAIT=${WAIT:-45}
NS=baseline

kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
for j in job-a job-b; do
  NAME=$j NS=$NS REPLICAS=$REPLICAS GPU=$GPU DURATION=600 ./scripts/gen-dist-job.sh > "manifests/baseline/$j.yaml"
done

clean() {
  kubectl -n $NS delete job,svc -l app.kubernetes.io/part-of=gpu-sched-test --ignore-not-found --wait=true >/dev/null
  kubectl -n $NS wait --for=delete pod -l job-name --timeout=120s >/dev/null 2>&1 || true
}

running() { kubectl -n $NS get pods -l job-name="$1" --field-selector=status.phase=Running -o name | wc -l; }
rdzv_done() {
  local n=0
  for p in $(kubectl -n $NS get pods -l job-name="$1" --field-selector=status.phase=Running -o name); do
    kubectl -n $NS logs "$p" 2>/dev/null | grep -q "rendezvous done" && n=$((n+1))
  done
  echo $n
}

{
  echo "# Phase 0 / S0: 기본 kube-scheduler, Job 2개(Pod ${REPLICAS} x GPU ${GPU}) 동시 제출 (총 64 GPU)"
  echo
  echo "| trial | job-a Running | job-b Running | job-a rendezvous 완료 | job-b rendezvous 완료 | 놀고 있는 GPU | 결과 |"
  echo "|---|---|---|---|---|---|---|"
} > "$OUT/s0-summary-$TAG.md"

declare -A count=([deadlock]=0 [partial]=0 [clean]=0)
for t in $(seq 1 "$TRIALS"); do
  clean
  kubectl apply -f manifests/baseline/job-a.yaml >/dev/null & kubectl apply -f manifests/baseline/job-b.yaml >/dev/null & wait
  sleep "$WAIT"
  ra=$(running job-a); rb=$(running job-b)
  da=$(rdzv_done job-a); db=$(rdzv_done job-b)
  idle=0
  [[ $da -lt $REPLICAS ]] && idle=$((idle + ra * GPU))
  [[ $db -lt $REPLICAS ]] && idle=$((idle + rb * GPU))
  if [[ $da -lt $REPLICAS && $db -lt $REPLICAS ]]; then r=deadlock
  elif [[ $idle -gt 0 ]]; then r=partial
  else r=clean; fi
  count[$r]=$(( ${count[$r]} + 1 ))
  echo "| $t | $ra | $rb | $da/$REPLICAS | $db/$REPLICAS | $idle | $r |" | tee -a "$OUT/s0-summary-$TAG.md"
  if [[ $t -eq $TRIALS ]]; then
    {
      echo "## 마지막 trial 상세 ($(date -u +%FT%TZ))"
      kubectl -n $NS get pods -o wide --sort-by=.metadata.name
      echo
      for p in $(kubectl -n $NS get pods --field-selector=status.phase=Running -o name); do
        echo "$p: $(kubectl -n $NS logs "$p" --tail=1)"
      done
      echo
      kubectl -n $NS get events --field-selector reason=FailedScheduling -o custom-columns=OBJ:.involvedObject.name,MSG:.message | tail -3
    } > "$OUT/s0-last-trial-$TAG.txt"
  fi
done
clean

{
  echo
  echo "결과: deadlock ${count[deadlock]}회, partial ${count[partial]}회, clean ${count[clean]}회 (총 ${TRIALS}회)"
} | tee -a "$OUT/s0-summary-$TAG.md"
