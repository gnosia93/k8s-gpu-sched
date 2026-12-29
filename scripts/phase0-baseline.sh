#!/usr/bin/env bash
# Phase 0 / S0: 기본 kube-scheduler만으로 분산 학습 Job 2개를 동시에 제출해서 deadlock을 재현한다.
#
# 환경: fake-gpu 노드 8대 x GPU 8 = 64 GPU
# Job: Pod 5개 x GPU 8 = 40 GPU 짜리 Job 2개 (합계 80 GPU > 64 GPU)
# 기대 결과: kube-scheduler는 Pod 단위로 배치하므로 두 Job이 GPU를 나눠 가진 채
#            둘 다 rendezvous를 끝내지 못하고 멈춘다(deadlock).
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=results/phase0
mkdir -p "$OUT"

kubectl create namespace baseline --dry-run=client -o yaml | kubectl apply -f -
kubectl -n baseline delete job,svc -l app.kubernetes.io/part-of=gpu-sched-test --ignore-not-found --wait=true

for j in job-a job-b; do
  NAME=$j NS=baseline REPLICAS=5 GPU=8 DURATION=60 ./scripts/gen-dist-job.sh > "manifests/baseline/$j.yaml"
done
# 두 Job을 거의 동시에 제출
kubectl apply -f manifests/baseline/job-a.yaml & kubectl apply -f manifests/baseline/job-b.yaml & wait

WAIT=${WAIT:-180}
echo "waiting ${WAIT}s ..."
sleep "$WAIT"

{
  echo "## $(date -u +%FT%TZ) pods"
  kubectl -n baseline get pods -o wide --sort-by=.metadata.name
  echo
  echo "## pods per job / phase"
  kubectl -n baseline get pods -o jsonpath='{range .items[*]}{.metadata.labels.job-name}{" "}{.status.phase}{"\n"}{end}' | sort | uniq -c
  echo
  echo "## rendezvous status (last log line per running pod)"
  for p in $(kubectl -n baseline get pods --field-selector=status.phase=Running -o name); do
    echo "$p: $(kubectl -n baseline logs "$p" --tail=1)"
  done
  echo
  echo "## pending reason"
  kubectl -n baseline get events --field-selector reason=FailedScheduling -o custom-columns=OBJ:.involvedObject.name,MSG:.message | tail -5
} | tee "$OUT/s0-deadlock.txt"
