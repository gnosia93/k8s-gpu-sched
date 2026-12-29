#!/usr/bin/env bash
# 분산 학습을 흉내 내는 Indexed Job + headless Service 매니페스트를 stdout으로 출력한다.
#
# busybox nslookup은 DNS search domain을 쓰지 않으므로 peer는 FQDN으로 조회한다.
# 각 Pod는 시작하면 rendezvous(torchrun처럼 모든 peer가 뜰 때까지 대기)를 하고,
# 모든 peer가 확인되면 DURATION초 동안 "학습"(sleep)한 뒤 종료한다.
# peer가 RDZV_TIMEOUT초 안에 모이지 않으면 실패(exit 1)한다. RDZV_TIMEOUT=0이면 무한 대기.
#
# 사용 예:
#   NAME=job-a REPLICAS=5 GPU=8 ./scripts/gen-dist-job.sh | kubectl apply -f -
#   NAME=team-a-1 NS=team-a QUEUE=lq-team-a PRIORITY=high REPLICAS=2 GPU=8 ./scripts/gen-dist-job.sh | kubectl create -f -
#
# 환경 변수:
#   NAME          Job 이름 (필수)
#   NS            namespace (기본 default)
#   REPLICAS      Pod 수 = parallelism = completions (기본 2)
#   GPU           Pod당 nvidia.com/gpu (기본 8)
#   DURATION      rendezvous 이후 sleep 초 (기본 120)
#   RDZV_TIMEOUT  rendezvous 대기 한도 초 (기본 0 = 무한)
#   BACKOFF_LIMIT Job backoffLimit (기본 0). evict 방식으로 선점하는 스케줄러(Volcano, KAI)에서는 0이면 선점 즉시 Job이 Failed가 된다
#   QUEUE         Kueue LocalQueue 이름 (있으면 kueue.x-k8s.io/queue-name label 추가)
#   PRIORITY      Kueue WorkloadPriorityClass 이름
#   SCHEDULER     schedulerName (기본 default-scheduler)
#   PRIORITY_CLASS  Pod spec.priorityClassName (Kubernetes PriorityClass, Volcano/KAI용)
#   NODE_ROLE     nodeSelector role 값 (기본 fake-gpu, 빈 값이면 nodeSelector 없음)
#   TAS_REQUIRED  Kueue TAS required topology level label (예: topology.example.com/rack)
#   TAS_PREFERRED Kueue TAS preferred topology level label
#   POD_ANNOTATIONS / POD_LABELS  추가할 Pod annotation/label (YAML 한 줄씩, 8칸 들여쓰기 없이 "key: value" 형태, 줄바꿈 구분)
#   JOB_LABELS    추가할 Job label (같은 형태)
#   JOB_ANNOTATIONS 추가할 Job annotation (같은 형태)
#   NO_SVC        1이면 headless Service를 만들지 않음 (KWOK 대규모 테스트용)
set -euo pipefail

: "${NAME:?NAME is required}"
NS=${NS:-default}
REPLICAS=${REPLICAS:-2}
GPU=${GPU:-8}
DURATION=${DURATION:-120}
RDZV_TIMEOUT=${RDZV_TIMEOUT:-0}
BACKOFF_LIMIT=${BACKOFF_LIMIT:-0}
SCHEDULER=${SCHEDULER:-default-scheduler}
NODE_ROLE=${NODE_ROLE-fake-gpu}
IMAGE=${IMAGE:-public.ecr.aws/docker/library/busybox:1.36}

indent() { sed "s/^/$1/"; }

job_labels="app.kubernetes.io/part-of: gpu-sched-test"
[[ -n "${QUEUE:-}" ]] && job_labels+=$'\n'"kueue.x-k8s.io/queue-name: ${QUEUE}"
[[ -n "${PRIORITY:-}" ]] && job_labels+=$'\n'"kueue.x-k8s.io/priority-class: ${PRIORITY}"
[[ -n "${JOB_LABELS:-}" ]] && job_labels+=$'\n'"${JOB_LABELS}"

pod_labels="job-name: ${NAME}"
[[ -n "${POD_LABELS:-}" ]] && pod_labels+=$'\n'"${POD_LABELS}"

pod_annotations="gpu-sched-test/replicas: \"${REPLICAS}\""
[[ -n "${TAS_REQUIRED:-}" ]] && pod_annotations+=$'\n'"kueue.x-k8s.io/podset-required-topology: ${TAS_REQUIRED}"
[[ -n "${TAS_PREFERRED:-}" ]] && pod_annotations+=$'\n'"kueue.x-k8s.io/podset-preferred-topology: ${TAS_PREFERRED}"
[[ -n "${POD_ANNOTATIONS:-}" ]] && pod_annotations+=$'\n'"${POD_ANNOTATIONS}"

node_selector=""
tolerations=""
case "${NODE_ROLE}" in
  "") ;;
  fake-gpu)
    node_selector="role: fake-gpu"
    tolerations=$'- key: role\n  operator: Equal\n  value: fake-gpu\n  effect: NoSchedule' ;;
  kwok)
    node_selector="type: kwok"
    tolerations=$'- key: kwok.x-k8s.io/node\n  operator: Exists\n  effect: NoSchedule' ;;
  gpu)
    node_selector="role: gpu"
    tolerations=$'- key: nvidia.com/gpu\n  operator: Exists\n  effect: NoSchedule' ;;
  *) node_selector="role: ${NODE_ROLE}" ;;
esac

if [[ "${NO_SVC:-0}" != "1" ]]; then
cat <<EOF
apiVersion: v1
kind: Service
metadata:
  name: ${NAME}
  namespace: ${NS}
  labels:
    app.kubernetes.io/part-of: gpu-sched-test
spec:
  clusterIP: None
  publishNotReadyAddresses: true
  selector:
    job-name: ${NAME}
---
EOF
fi
cat <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: ${NAME}
  namespace: ${NS}
  labels:
$(echo "${job_labels}" | indent '    ')
$( [[ -n "${JOB_ANNOTATIONS:-}" ]] && { echo "  annotations:"; echo "${JOB_ANNOTATIONS}" | indent '    '; } )
spec:
  completionMode: Indexed
  parallelism: ${REPLICAS}
  completions: ${REPLICAS}
  backoffLimit: ${BACKOFF_LIMIT}
  template:
    metadata:
      labels:
$(echo "${pod_labels}" | indent '        ')
      annotations:
$(echo "${pod_annotations}" | indent '        ')
    spec:
      schedulerName: ${SCHEDULER}
$( [[ -n "${PRIORITY_CLASS:-}" ]] && echo "      priorityClassName: ${PRIORITY_CLASS}" )
      subdomain: ${NAME}
      restartPolicy: Never
      terminationGracePeriodSeconds: 5
$( [[ -n "${node_selector}" ]] && { echo "      nodeSelector:"; echo "${node_selector}" | indent '        '; } )
$( [[ -n "${tolerations}" ]] && { echo "      tolerations:"; echo "${tolerations}" | indent '      '; } )
      containers:
      - name: worker
        image: ${IMAGE}
        env:
        - name: POD_NAMESPACE
          valueFrom:
            fieldRef:
              fieldPath: metadata.namespace
        - name: JOB
          value: ${NAME}
        - name: REPLICAS
          value: "${REPLICAS}"
        - name: DURATION
          value: "${DURATION}"
        - name: RDZV_TIMEOUT
          value: "${RDZV_TIMEOUT}"
        command: ["/bin/sh", "-c"]
        args:
        - |
          echo "\$(date -u +%FT%TZ) start index=\${JOB_COMPLETION_INDEX} waiting for \${REPLICAS} peers"
          start=\$(date +%s)
          while true; do
            ok=0
            i=0
            while [ \$i -lt \$REPLICAS ]; do
              nslookup "\${JOB}-\${i}.\${JOB}.\${POD_NAMESPACE}.svc.cluster.local" >/dev/null 2>&1 && ok=\$((ok+1))
              i=\$((i+1))
            done
            [ \$ok -eq \$REPLICAS ] && break
            now=\$(date +%s)
            if [ "\$RDZV_TIMEOUT" -gt 0 ] && [ \$((now-start)) -ge "\$RDZV_TIMEOUT" ]; then
              echo "\$(date -u +%FT%TZ) rendezvous timeout: \${ok}/\${REPLICAS} peers"; exit 1
            fi
            sleep 2
          done
          echo "\$(date -u +%FT%TZ) rendezvous done after \$((\$(date +%s)-start))s, training \${DURATION}s"
          sleep "\$DURATION"
          echo "\$(date -u +%FT%TZ) done"
        resources:
          requests:
            cpu: 10m
            memory: 16Mi
            nvidia.com/gpu: "${GPU}"
          limits:
            memory: 32Mi
            nvidia.com/gpu: "${GPU}"
EOF
