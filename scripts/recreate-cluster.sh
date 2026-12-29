#!/usr/bin/env bash
# 기존 eksctl cluster stack 삭제가 끝날 때까지 기다린 뒤 클러스터를 다시 만든다.
set -uo pipefail
cd "$(dirname "$0")/.."
R=ap-northeast-2; S=eksctl-k8s-gpu-sched-cluster
aws cloudformation wait stack-delete-complete --region $R --stack-name $S
echo "$(date -u +%FT%TZ) old stack deleted"
eksctl create cluster -f infra/cluster.yaml
