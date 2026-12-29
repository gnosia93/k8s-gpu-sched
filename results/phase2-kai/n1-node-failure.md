## N1. 실행 중 노드 장애 (drain) - KAI Scheduler

Pod 8 x GPU 8 Job(backoffLimit 6, gang minMember 8)이 Running일 때 노드 1대를 drain한다. 대체 Pod는 놓을 자리가 없다.
Kueue(S8)는 Workload 전체를 evict하고 노드가 복구될 때까지 재admission을 보류했다. 여기서는 남은 Pod 7개가 GPU를 붙잡고 있는지 본다.

12:24:10 submitted kai-a/big-1 queue=team-a replicas=8 gpu/pod=8 prio=train
### 2026-12-29T12:24:50Z drain 전

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                64             32         64
team-b                0              16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                       QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-big-1-8b128a0f-e864-4077-a850-245bc1c2f5be  team-a  train     8    -

big-1: Running=8

JOB          ACTIVE  FAILED_PODS  STATE
kai-a/big-1  8       0            Running/Waiting
```

drain: ip-192-168-100-32.ap-northeast-2.compute.internal (12:24:52)
### 2026-12-29T12:25:27Z drain 30s 후

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              56             64         -1
team-a                56             32         64
team-b                0              16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                       QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-big-1-8b128a0f-e864-4077-a850-245bc1c2f5be  team-a  train     8    -

big-1: Pending=1 Running=7

JOB          ACTIVE  FAILED_PODS  STATE
kai-a/big-1  8       1            Running/Waiting
```

### 2026-12-29T12:26:28Z drain 90s 후: 남은 Pod가 GPU를 계속 붙잡고 있는가

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              0              64         -1
team-a                0              32         64
team-b                0              16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                       QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-big-1-8b128a0f-e864-4077-a850-245bc1c2f5be  team-a  train     8    -


JOB          ACTIVE  FAILED_PODS  STATE
kai-a/big-1  0       9            FailureTarget,Failed
```

```
Evict                  pg-big-1-8b128a0f-e864-4077-a850-245bc1c2f5be   Workload doesn't meet the minimum required number of pods (8), evicting remaining pod: kai-a/big-1-3-rbr5h
Killing                big-1-7-sz7bl                                   Stopping container worker
Evict                  pg-big-1-8b128a0f-e864-4077-a850-245bc1c2f5be   Workload doesn't meet the minimum required number of pods (8), evicting remaining pod: kai-a/big-1-7-sz7bl
Evict                  pg-big-1-8b128a0f-e864-4077-a850-245bc1c2f5be   Workload doesn't meet the minimum required number of pods (8), evicting remaining pod: kai-a/big-1-1-vrtfb
Killing                big-1-2-s2fvh                                   Stopping container worker
Evict                  pg-big-1-8b128a0f-e864-4077-a850-245bc1c2f5be   Workload doesn't meet the minimum required number of pods (8), evicting remaining pod: kai-a/big-1-5-qf5rz
SuccessfulDelete       big-1                                           Deleted pod: big-1-0-8vrbb
BackoffLimitExceeded   big-1                                           Job has reached the specified backoff limit
```
uncordon: ip-192-168-100-32.ap-northeast-2.compute.internal (12:26:30)
### 2026-12-29T12:27:30Z uncordon 60s 후

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              0              64         -1
team-a                0              32         64
team-b                0              16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                       QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-big-1-8b128a0f-e864-4077-a850-245bc1c2f5be  team-a  train     8    -


JOB          ACTIVE  FAILED_PODS  STATE
kai-a/big-1  0       9            FailureTarget,Failed
```

