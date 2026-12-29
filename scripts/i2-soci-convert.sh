#!/usr/bin/env bash
# I2-15: SOCI index manifest v2 만들기. EKS AL2023 노드에 들어 있는 soci CLI(soci-snapshotter rpm)와 ctr을 그대로 쓴다
# 노드 역할에는 ECR push 권한이 없어서, 실행하는 쪽의 ECR 토큰을 Secret으로 넘기고 끝나면 지운다
# 사용법: scripts/i2-soci-convert.sh <role> <원본 이미지> <SOCI 이미지>
set -euo pipefail
ROLE=$1 SRC=$2 DST=$3
N=$(kubectl get nodes -l role=$ROLE -o jsonpath='{.items[0].metadata.name}')
kubectl -n default create secret generic ecr-push --from-literal=token="$(aws ecr get-login-password --region ap-northeast-2)" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
cat <<YAML | kubectl apply -f - >/dev/null
apiVersion: v1
kind: Pod
metadata: {name: soci-convert, namespace: default}
spec:
  nodeName: $N
  hostPID: true
  restartPolicy: Never
  tolerations: [{operator: Exists}]
  containers:
  - name: c
    image: public.ecr.aws/docker/library/busybox:1.36
    securityContext: {privileged: true}
    env: [{name: TOKEN, valueFrom: {secretKeyRef: {name: ecr-push, key: token}}}]
    command: ["nsenter","-t","1","-m","-u","-i","-n","-p","--","sh","-c",
      "set -e; NS=soci-build; t=\$(date +%s); ctr -n \$NS images pull --user AWS:\$TOKEN $SRC >/dev/null; echo pull \$((\$(date +%s)-t))s; t=\$(date +%s); soci --namespace \$NS convert $SRC $DST; echo convert \$((\$(date +%s)-t))s; t=\$(date +%s); ctr -n \$NS images push --user AWS:\$TOKEN $DST >/dev/null; echo push \$((\$(date +%s)-t))s; soci --namespace \$NS index list | head; ctr -n \$NS images rm --sync $SRC $DST >/dev/null"]
YAML
kubectl -n default wait --for=jsonpath='{.status.phase}'=Succeeded pod/soci-convert --timeout=3600s || true
kubectl -n default logs soci-convert
kubectl -n default delete pod soci-convert --wait=false >/dev/null; kubectl -n default delete secret ecr-push >/dev/null
