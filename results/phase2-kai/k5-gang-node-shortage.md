## K5. 실제 노드가 부족한 경우 (노드 1대 cordon, 실제 GPU 56)

A가 Pod 8 x GPU 8 = 64 GPU Job을 제출한다. KAI gang은 8개를 모두 배치할 수 없으면 하나도 bind하지 않아야 한다.

cordon: node/ip-192-168-100-32.ap-northeast-2.compute.internal

10:56:58 submitted kai-a/big-1 queue=team-a replicas=8 gpu/pod=8 prio=train
### 2026-12-29T10:57:58Z 60s 후

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              0              64         -1
team-a                0              32         64
team-b                0              16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                       QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-big-1-e52a9e9f-e43e-41b8-8625-f80aeac16e50  team-a  train     8    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were found for 7 pods while 8 are requi

big-1: Pending=8

JOB          ACTIVE  FAILED_PODS  STATE
kai-a/big-1  8       0            Running/Waiting
```

```
PodGrouperWarning   failed to find Job: <kai-a/job-b>, uid: <45f4b629-60b6-4112-845f-613bac0ce6d6>: jobs.batch "job-b" not found
Unschedulable       OverLimit: team-a quota has reached the allowable limit of GPUs. Limit is 64 GPUs, currently 40 GPUs allocated and workload requested 40 GPUs.
PodGrouperWarning   failed to find Job: <kai-a/job-b>, uid: <360fe36e-791b-4ab8-b110-314cf7d977a1>: jobs.batch "job-b" not found
```
uncordon: node/ip-192-168-100-32.ap-northeast-2.compute.internal
### 2026-12-29T10:58:30Z uncordon 30s 후: 8개 모두 Running이어야 함

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                64             32         64
team-b                0              16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                       QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-big-1-e52a9e9f-e43e-41b8-8625-f80aeac16e50  team-a  train     8    -

big-1: Running=8

JOB          ACTIVE  FAILED_PODS  STATE
kai-a/big-1  8       0            Running/Waiting
```

