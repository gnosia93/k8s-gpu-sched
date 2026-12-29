#!/usr/bin/env bash
# G4: MIG(Multi-Instance GPU) 분할 + Kueue MIG 자원 쿼터
#   A100(p4d), H100(p5), H200(p5en), B300(p6-b300) 어느 것이든 동작하도록
#   MIG 분할 후 노드가 보고하는 nvidia.com/mig-* resource를 읽어 Kueue ClusterQueue를 만든다.
#
# 사용법: GPU_TYPE=a100|h100|h200|b300 PROFILE=all-balanced scripts/phase3-g4-mig.sh
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=results/phase3; mkdir -p $OUT
IMAGE=nvcr.io/nvidia/cuda:12.9.1-base-ubuntu24.04
GPU_TYPE=${GPU_TYPE:-a100}
NODE=$(kubectl get nodes -l gpu-type="$GPU_TYPE" -o name | head -1 | sed 's#node/##')
PROFILE=${PROFILE:-all-balanced}
[[ -n "$NODE" ]] || { echo "gpu-type=$GPU_TYPE 노드 없음"; exit 1; }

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
          requests: {cpu: 100m, memory: 256Mi, $3: 1}
          limits: {memory: 256Mi, $3: 1}
YAML
}

mig_res() { kubectl get node "$NODE" -o json | jq -r '.status.allocatable | to_entries[] | select(.key|startswith("nvidia.com/mig-")) | select(.value!="0") | "\(.key) \(.value)"' | sort -t- -k2 -V; }

{
INST=$(kubectl get node "$NODE" -o jsonpath='{.metadata.labels.node\.kubernetes\.io/instance-type}')
echo "## G4. MIG 분할 + Kueue MIG 쿼터 ($INST, 노드 $NODE)"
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
# 주의: label을 바꾸기 직전 state가 이미 success(이전 설정)일 수 있다. state만 보면 바로 끝난 것으로 착각한다.
# 그래서 노드 allocatable에 nvidia.com/mig-* resource가 실제로 나타날 때까지 기다린다(최대 20분).
st=""
for i in $(seq 1 80); do
  st=$(kubectl get node "$NODE" -o jsonpath='{.metadata.labels.nvidia\.com/mig\.config\.state}')
  [[ "$st" == "failed" ]] && { echo "MIG 설정 실패"; break; }
  [[ "$st" == "success" && -n "$(mig_res)" ]] && break
  sleep 15
done
sleep 20
echo "mig.config.state=$st, 걸린 시간 $(( $(date +%s) - t0 ))초"
echo
echo "### MIG 분할 후"
echo '```'
kubectl get node "$NODE" -o json | jq -r '.status.allocatable | to_entries[] | select(.key|startswith("nvidia.com")) | "\(.key)=\(.value)"'
echo '```'
echo
mapfile -t RES < <(mig_res)
[[ ${#RES[@]} -gt 0 ]] || { echo "MIG resource 없음. 중단"; exit 1; }
SMALL=${RES[0]% *}; SMALL_N=${RES[0]#* }
BIG=${RES[-1]% *}
QUOTA=$(( SMALL_N / 2 ))   # 가장 작은 프로파일 쿼터는 노드에 있는 개수의 절반으로 둔다(쿼터가 실제 개수보다 먼저 막는지 보기 위해)
{
  cat <<YAML
apiVersion: kueue.x-k8s.io/v1beta2
kind: ResourceFlavor
metadata: {name: mig-$GPU_TYPE}
spec:
  nodeLabels: {gpu-type: $GPU_TYPE}
  tolerations: [{key: nvidia.com/gpu, operator: Exists, effect: NoSchedule}]
---
apiVersion: kueue.x-k8s.io/v1beta2
kind: ClusterQueue
metadata: {name: cq-mig}
spec:
  namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: team-gpu}}
  resourceGroups:
  - coveredResources: ["cpu", "memory"$(for r in "${RES[@]}"; do printf ', "%s"' "${r% *}"; done)]
    flavors:
    - name: mig-$GPU_TYPE
      resources:
      - {name: cpu, nominalQuota: "90"}
      - {name: memory, nominalQuota: 900Gi}
YAML
  for r in "${RES[@]}"; do
    n=${r#* }; [[ "${r% *}" == "$SMALL" ]] && n=$QUOTA
    echo "      - {name: ${r% *}, nominalQuota: $n}"
  done
  cat <<YAML
---
apiVersion: kueue.x-k8s.io/v1beta2
kind: LocalQueue
metadata: {name: lq-mig, namespace: team-gpu}
spec: {clusterQueue: cq-mig}
YAML
} > .tmp/kueue-mig-generated.yaml
kubectl create ns team-gpu --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl delete clusterqueue cq-mig --ignore-not-found >/dev/null 2>&1 || true
kubectl apply -f .tmp/kueue-mig-generated.yaml >/dev/null
sleep 3
echo "### Kueue 설정 (노드가 보고한 MIG resource로 생성)"
echo '```yaml'; sed -n '/resources:/,/^---/p' .tmp/kueue-mig-generated.yaml | head -20; echo '```'
echo
PER=4; JOBS=$(( QUOTA / PER + 1 ))
echo "### Kueue로 MIG Job 제출"
echo "- mig-small-1..$JOBS: Job $JOBS개 x Pod $PER개 x $SMALL (합계 $((JOBS*PER)) > 쿼터 $QUOTA → 마지막 Job은 쿼터 대기여야 함)"
echo "- mig-big: Pod 2개 x $BIG"
echo
for j in $(seq 1 "$JOBS"); do mig_job mig-small-$j $PER "$SMALL" | kubectl create -f - >/dev/null; done
mig_job mig-big 2 "$BIG" | kubectl create -f - >/dev/null
sleep 90
echo '```'
kubectl -n team-gpu get workloads
echo
kubectl get clusterqueue cq-mig -o json | jq -r '.status.flavorsUsage[0].resources[] | select(.name|startswith("nvidia")) | "\(.name) used=\(.total)"'
echo
echo "Pod 안에서 본 MIG 장치 (예시 3개):"
for p in $(kubectl -n team-gpu get pods -l job-name=mig-small-1 -o name | head -2) $(kubectl -n team-gpu get pods -l job-name=mig-big -o name | head -1); do
  echo "$p: $(kubectl -n team-gpu logs $p 2>/dev/null | tr -s ' ' | head -1)"
done
echo '```'
} | tee "$OUT/g4-mig-$GPU_TYPE.md"
