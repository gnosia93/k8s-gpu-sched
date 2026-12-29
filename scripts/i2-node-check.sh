#!/usr/bin/env bash
# I2: 노드 설정이 실제로 들어갔는지 확인 (privileged Pod + nsenter로 호스트에서 명령 실행)
# 사용법: scripts/i2-node-check.sh <role> ['<호스트에서 실행할 명령>']
set -euo pipefail
ROLE=$1
CMD=${2:-'echo "## snapshotter"; grep -n "snapshotter\|discard_unpacked\|config_path" /etc/containerd/config.toml; echo "## kubelet"; grep -ho "\"serializeImagePulls\": *[a-z]*\|\"maxParallelImagePulls\": *[0-9]*\|\"imageServiceEndpoint\": *\"[^\"]*\"" /etc/kubernetes/kubelet/config.json /etc/kubernetes/kubelet/config.json.d/* 2>/dev/null; echo "## soci"; systemctl is-active soci-snapshotter.service soci-snapshotter.socket 2>&1 | paste -sd" "; grep -E "^\[pull_modes|^enable|max_concurrent" /etc/soci-snapshotter-grpc/config.toml 2>/dev/null; echo "## disk"; findmnt -no SOURCE,TARGET /var/lib/containerd; lsblk -dno NAME,SIZE,TYPE | grep -v loop'}
N=$(kubectl get nodes -l role=$ROLE -o jsonpath='{.items[0].metadata.name}')
P=chk-$ROLE-$RANDOM
kubectl run $P -n default --rm -i --restart=Never --image=public.ecr.aws/docker/library/busybox:1.36 \
  --overrides="{\"spec\":{\"nodeName\":\"$N\",\"hostPID\":true,\"tolerations\":[{\"operator\":\"Exists\"}],\"containers\":[{\"name\":\"c\",\"image\":\"public.ecr.aws/docker/library/busybox:1.36\",\"securityContext\":{\"privileged\":true},\"command\":[\"nsenter\",\"-t\",\"1\",\"-m\",\"-u\",\"-i\",\"-n\",\"-p\",\"--\",\"sh\",\"-c\",$(printf '%s' "$CMD" | python3 -c 'import json,sys;print(json.dumps(sys.stdin.read()))')]}]}}" 2>&1 | grep -v "^pod .* deleted"
