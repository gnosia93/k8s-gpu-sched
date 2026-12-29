#!/usr/bin/env bash
# G4: p4d.24xlarge(A100 40GB x8) MIG 분할 + Kueue MIG 자원 스케줄링
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=results/phase3; mkdir -p $OUT
IMAGE=nvcr.io/nvidia/cuda:12.9.1-base-ubuntu24.04
NODE=$(kubectl get nodes -l gpu-type=a100 -o name | head -1 | sed 's#node/##')
PROFILE=${PROFILE:-all-balanced}

mig_job() {  # mig_job <name> <replicas> <resource>
cat <<YAML
apiVersion: batch/v1
kind: Job
metadata:
  name: $1
  namespace: team-gpu
  labels: {app.kubernetes.io/part-of: gpu-sched-test, kueue.x-k8s.io/queue-name: lq-mig}
spec:
  parallelism: $2
  completions: $2
  backoffLimit: 0
  template:
    spec:
      restartPolicy: Never
      tolerations: [{key: nvidia.com/gpu, operator: Exists, effect: NoSchedule}]
      containers:
      - name: c
        image: $IMAGE
        command: ["/bin/bash","-c","nvidia-smi -L | grep MIG; sleep 180"]
        resources:
          requests: {cpu: 100m, memory: 256Mi, nvidia.com/$3: 1}
          limits: {memory: 256Mi, nvidia.com/$3: 1}
YAML
}

{
echo "## G4. A100 MIG (p4d.24xlarge, 노드 $NODE)"
echo
echo "### MIG 분할 전"
echo '```'
kubectl get node "$NODE" -o json | jq -r '.status.allocatable | to_entries[] | select(.key|startswith("nvidia.com")) | "\(.key)=\(.value)"'
kubectl get node "$NODE" -o jsonpath='{.metadata.labels.nvidia\.com/gpu\.product} mig.capable={.metadata.labels.nvidia\.com/mig\.capable}{"\n"}'
echo '```'
echo
t0=$(date +%s)
kubectl label node "$NODE" nvidia.com/mig.config="$PROFILE" --overwrite >/dev/null
echo "label nvidia.com/mig.config=$PROFILE 적용 ($(date -u +%T))"
for i in $(seq 1 60); do
  st=$(kubectl get node "$NODE" -o jsonpath='{.metadata.labels.nvidia\.com/mig\.config\.state}')
  [[ "$st" == "success" ]] && break
  [[ "$st" == "failed" ]] && { echo "MIG 설정 실패"; break; }
  sleep 15
done
sleep 30
echo "mig.config.state=$st, 걸린 시간 $(( $(date +%s) - t0 ))초"
echo
echo "### MIG 분할 후"
echo '```'
kubectl get node "$NODE" -o json | jq -r '.status.allocatable | to_entries[] | select(.key|startswith("nvidia.com")) | "\(.key)=\(.value)"'
echo '```'
echo
kubectl apply -f manifests/gpu/kueue-mig.yaml >/dev/null
sleep 3
echo "### Kueue로 MIG Job 제출"
echo "- mig1-a..e: Job 5개 x Pod 4개 x mig-1g.5gb (합계 20 > 쿼터 16 → 1개는 대기)"
echo "- mig3-a: Pod 2개 x mig-3g.20gb"
echo
for j in a b c d e; do mig_job mig1-$j 4 mig-1g.5gb | kubectl create -f - >/dev/null; done
mig_job mig3-a 2 mig-3g.20gb | kubectl create -f - >/dev/null
sleep 60
echo '```'
kubectl -n team-gpu get workloads
echo
kubectl get clusterqueue cq-mig -o json | jq -r '.status.flavorsUsage[0].resources[] | select(.name|startswith("nvidia")) | "\(.name) used=\(.total)"'
echo
echo "Pod 안에서 본 MIG 장치 (예시 3개):"
for p in $(kubectl -n team-gpu get pods -l job-name=mig1-a -o name | head -2) $(kubectl -n team-gpu get pods -l job-name=mig3-a -o name | head -1); do
  echo "$p: $(kubectl -n team-gpu logs $p 2>/dev/null | tr -s ' ' | head -1)"
done
echo '```'
} | tee $OUT/g4-mig.md
