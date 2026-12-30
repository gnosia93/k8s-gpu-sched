#!/usr/bin/env bash
# 실제 GPU용 분산 Job: Pod REPLICAS개 x GPU 1, rendezvous 후 각 Pod에서 nvidia-smi 실행
# 사용 예: NAME=g2-a ./scripts/gen-gpu-job.sh | kubectl create -f -
set -euo pipefail
: "${NAME:?}"
NS=${NS:-team-gpu}; REPLICAS=${REPLICAS:-2}; QUEUE=${QUEUE:-lq-gpu-l4}; DURATION=${DURATION:-60}
IMAGE=${IMAGE:-nvcr.io/nvidia/cuda:12.9.1-base-ubuntu24.04}
cat <<YAML
apiVersion: v1
kind: Service
metadata: {name: ${NAME}, namespace: ${NS}, labels: {app.kubernetes.io/part-of: gpu-sched-test}}
spec: {clusterIP: None, publishNotReadyAddresses: true, selector: {job-name: ${NAME}}}
---
apiVersion: batch/v1
kind: Job
metadata:
  name: ${NAME}
  namespace: ${NS}
  labels: {app.kubernetes.io/part-of: gpu-sched-test, kueue.x-k8s.io/queue-name: ${QUEUE}}
spec:
  completionMode: Indexed
  parallelism: ${REPLICAS}
  completions: ${REPLICAS}
  backoffLimit: 0
  template:
    metadata:
      labels: {job-name: ${NAME}}
      annotations: {kueue.x-k8s.io/podset-required-topology: topology.kubernetes.io/zone}
    spec:
      subdomain: ${NAME}
      restartPolicy: Never
      tolerations: [{key: nvidia.com/gpu, operator: Exists, effect: NoSchedule}]
      containers:
      - name: worker
        image: ${IMAGE}
        env:
        - {name: NS, valueFrom: {fieldRef: {fieldPath: metadata.namespace}}}
        - {name: NODE, valueFrom: {fieldRef: {fieldPath: spec.nodeName}}}
        command: ["/bin/bash", "-ec"]
        args:
        - |
          s=\$(date +%s)
          for i in \$(seq 0 \$((${REPLICAS}-1))); do
            until getent hosts ${NAME}-\$i.${NAME}.\$NS.svc.cluster.local >/dev/null; do sleep 2; done
          done
          echo "\$(date -u +%T) index=\$JOB_COMPLETION_INDEX node=\$NODE rendezvous done after \$((\$(date +%s)-s))s"
          nvidia-smi --query-gpu=name,uuid,memory.total --format=csv,noheader
          sleep ${DURATION}
          echo "\$(date -u +%T) done"
        resources:
          requests: {cpu: 500m, memory: 1Gi, nvidia.com/gpu: 1}
          limits: {memory: 1Gi, nvidia.com/gpu: 1}
YAML
