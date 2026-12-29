#!/usr/bin/env bash
# role=fake-gpu 노드에 가짜 GPU(extended resource)와 토폴로지 label을 붙인다.
#
#   - status.capacity 에 nvidia.com/gpu=${GPU_PER_NODE} 추가 (kubelet이 allocatable에 반영)
#   - 노드 이름 순으로 정렬해서 block/rack label 부여
#       노드 0-3 -> block-0, 노드 4-7 -> block-1
#       노드 2개마다 rack 하나 (rack-0 .. rack-3)
#
# 노드가 교체되면 patch가 사라지므로 다시 실행한다. 여러 번 실행해도 결과는 같다.
set -euo pipefail

GPU_PER_NODE=${GPU_PER_NODE:-8}
NODES_PER_RACK=${NODES_PER_RACK:-2}
RACKS_PER_BLOCK=${RACKS_PER_BLOCK:-2}

mapfile -t nodes < <(kubectl get nodes -l role=fake-gpu -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' | sort)
echo "fake-gpu nodes: ${#nodes[@]}"

i=0
for n in "${nodes[@]}"; do
  rack=$(( i / NODES_PER_RACK ))
  block=$(( rack / RACKS_PER_BLOCK ))
  kubectl patch node "$n" --subresource=status --type=json \
    -p "[{\"op\":\"add\",\"path\":\"/status/capacity/nvidia.com~1gpu\",\"value\":\"${GPU_PER_NODE}\"}]" >/dev/null
  kubectl label node "$n" --overwrite \
    topology.example.com/block="block-${block}" \
    topology.example.com/rack="rack-${rack}" \
    nvidia.com/gpu.product=FAKE-GPU >/dev/null
  echo "$n gpu=${GPU_PER_NODE} block-${block} rack-${rack}"
  i=$(( i + 1 ))
done

sleep 5
kubectl get nodes -l role=fake-gpu \
  -L topology.example.com/block,topology.example.com/rack \
  -o custom-columns='NAME:.metadata.name,GPU:.status.allocatable.nvidia\.com/gpu,BLOCK:.metadata.labels.topology\.example\.com/block,RACK:.metadata.labels.topology\.example\.com/rack'
