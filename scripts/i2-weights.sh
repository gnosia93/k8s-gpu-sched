#!/usr/bin/env bash
# I2-17: S3에 둔 모델 weight 10 GiB를 Pod에서 읽는 시간 (manifests/i2/weights.yaml 먼저 apply)
# 사용법: scripts/i2-weights.sh <s3cp|mp|fsx> [라벨]
set -euo pipefail
cd "$(dirname "$0")/.."
M=$1 L=${2:-$1}
N=$(kubectl get nodes -l role=i2-base -o jsonpath='{.items[0].metadata.name}')
#   경로: Mountpoint는 prefix models/를 마운트 루트로 쓴다. FSx(ImportPath s3://<bucket>/models)는 S3 key 그대로 /models/demo에 보인다
read_cmd() { echo "t=\$(date +%s); for f in $1/*.safetensors; do cat \"\$f\" > /dev/null & done; wait; echo \"read_s=\$(( \$(date +%s) - t ))\"; du -sh $1 2>/dev/null | tail -1"; }
case $M in
  s3cp) IMG=public.ecr.aws/aws-cli/aws-cli:2.22.35; VOL='{"name":"w","emptyDir":{}}'
        CMD='t=$(date +%s); aws s3 cp --recursive --only-show-errors s3://i2-weights-499514681453/models/demo/ /w/demo/; echo "read_s=$(( $(date +%s) - t ))"; du -sh /w/demo';;
  mp)   IMG=public.ecr.aws/docker/library/busybox:1.36; VOL='{"name":"w","persistentVolumeClaim":{"claimName":"weights-s3"}}'; CMD=$(read_cmd /w/demo);;
  fsx)  IMG=public.ecr.aws/docker/library/busybox:1.36; VOL='{"name":"w","persistentVolumeClaim":{"claimName":"weights-fsx"}}'; CMD=$(read_cmd /w/models/demo);;
esac
P=w-$M-$RANDOM
cat <<YAML | kubectl apply -f - >/dev/null
apiVersion: v1
kind: Pod
metadata: {name: $P, namespace: i2-weights}
spec:
  nodeName: $N
  restartPolicy: Never
  serviceAccountName: weights-reader
  tolerations: [{operator: Exists}]
  containers:
  - name: c
    image: $IMG
    command: ["sh","-c",$(printf '%s' "$CMD" | python3 -c 'import json,sys;print(json.dumps(sys.stdin.read()))')]
    volumeMounts: [{name: w, mountPath: /w}]
  volumes: [$VOL]
YAML
kubectl -n i2-weights wait --for=jsonpath='{.status.phase}'=Succeeded pod/$P --timeout=1800s >/dev/null || kubectl -n i2-weights describe pod $P | tail -5
echo "- $L: $(kubectl -n i2-weights logs $P | paste -sd' ')"
kubectl -n i2-weights delete pod $P --wait=false >/dev/null
