#!/usr/bin/env bash
# G3: GPU 공유. 노드 A = device plugin time-slicing(4), 노드 B = KAI fractional GPU(0.5 x 2)
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=results/phase3; mkdir -p $OUT
IMAGE=nvcr.io/nvidia/cuda:12.9.1-base-ubuntu24.04
mapfile -t N < <(kubectl get nodes -l gpu-type=l4 -o name | sort | sed 's#node/##')
A=${N[0]}; B=${N[1]}
kubectl -n team-gpu delete job,svc --all --ignore-not-found --wait=true >/dev/null 2>&1 || true

pod() {  # pod <ns> <name> <node> <extra-yaml-meta> <extra-yaml-spec> <resources>
cat <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: $2
  namespace: $1
$4
spec:
  restartPolicy: Never
  nodeSelector: {kubernetes.io/hostname: $3}
  tolerations: [{key: nvidia.com/gpu, operator: Exists, effect: NoSchedule}]
$5
  containers:
  - name: c
    image: $IMAGE
    command: ["/bin/bash","-c","nvidia-smi --query-gpu=name,uuid --format=csv,noheader; echo CUDA_VISIBLE=\${NVIDIA_VISIBLE_DEVICES:-none}; sleep 120"]
$6
YAML
}

{
echo "## G3. GPU 공유"
echo
echo "### G3a. time-slicing (노드 A: $A)"
echo
kubectl apply -f manifests/gpu/time-slicing.yaml >/dev/null
kubectl patch clusterpolicies.nvidia.com cluster-policy --type merge \
  -p '{"spec":{"devicePlugin":{"config":{"name":"time-slicing-config","default":""}}}}' >/dev/null
kubectl label node "$A" nvidia.com/device-plugin.config=l4-ts4 --overwrite >/dev/null
for i in $(seq 1 30); do
  g=$(kubectl get node "$A" -o jsonpath='{.status.allocatable.nvidia\.com/gpu}')
  [[ "$g" == "4" ]] && break; sleep 10
done
echo '```'
kubectl get nodes -l gpu-type=l4 -o custom-columns='NODE:.metadata.name,ALLOCATABLE_GPU:.status.allocatable.nvidia\.com/gpu,REPLICAS_LABEL:.metadata.labels.nvidia\.com/gpu\.replicas,SHARING:.metadata.labels.nvidia\.com/gpu\.sharing-strategy'
echo '```'
kubectl create ns ts-test --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n ts-test delete pod --all --ignore-not-found >/dev/null
for i in 1 2 3 4; do
  pod ts-test ts-$i "$A" "" "" "    resources: {limits: {nvidia.com/gpu: 1}}" | kubectl apply -f - >/dev/null
done
kubectl -n ts-test wait --for=condition=Ready pod --all --timeout=180s >/dev/null || true
sleep 5
echo
echo "Pod 4개 (각각 nvidia.com/gpu: 1 요청):"
echo '```'
for i in 1 2 3 4; do echo "ts-$i: $(kubectl -n ts-test get pod ts-$i -o jsonpath='{.status.phase} {.spec.nodeName}') | $(kubectl -n ts-test logs ts-$i 2>/dev/null | head -1)"; done
echo '```'
echo
echo "### G3b. KAI fractional GPU (노드 B: $B)"
echo
kubectl -n kai-a delete pod -l app=frac --ignore-not-found >/dev/null
for i in 1 2; do
  pod kai-a frac-$i "$B" \
"  labels: {app: frac, kai.scheduler/queue: team-a}
  annotations: {gpu-fraction: \"0.5\"}" \
"  schedulerName: kai-scheduler
  priorityClassName: train" "" | kubectl apply -f - >/dev/null
done
kubectl -n kai-a wait --for=condition=Ready pod -l app=frac --timeout=240s >/dev/null || true
sleep 5
echo "Pod 2개 (각각 gpu-fraction: 0.5, nvidia.com/gpu 요청 없음):"
echo '```'
for i in 1 2; do echo "frac-$i: $(kubectl -n kai-a get pod frac-$i -o jsonpath='{.status.phase} {.spec.nodeName}') | $(kubectl -n kai-a logs frac-$i 2>/dev/null | tr '\n' ' ')"; done
echo
echo "KAI reservation pod:"
kubectl get pods -A -o wide 2>/dev/null | grep -i reservation | awk '{print $1,$2,$4,$8}' || echo "(없음)"
echo '```'
} | tee $OUT/g3-gpu-sharing.md

kubectl -n ts-test delete pod --all --wait=false >/dev/null
kubectl -n kai-a delete pod -l app=frac --wait=false >/dev/null
