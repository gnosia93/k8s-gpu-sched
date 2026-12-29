## K0. Phase 0 deadlock 조건 (Job 2개, Pod 10 x GPU 4 = 40 GPU)을 KAI gang으로

10:40:24 submitted kai-a/job-b queue=team-a replicas=10 gpu/pod=4 prio=train
10:40:24 submitted kai-a/job-a queue=team-a replicas=10 gpu/pod=4 prio=train
### 2026-12-29T10:41:09Z trial 1, 45s 후: 한 Job만 Pod 10개 Running, 다른 Job은 Pod 0개 Running이어야 함

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              40             64         -1
team-a                40             32         64
team-b                0              16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                       QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-job-a-6ef11e5c-fc5a-4f96-aa11-1c380db550d7  team-a  train     10   -
kai-a      pg-job-b-45f4b629-60b6-4112-845f-613bac0ce6d6  team-a  train     10   UnschedulableOnNodePool:Unschedulable:OverLimit: team-a quota has reached the allowable limit of GPUs. Limit

job-a: Running=10
job-b: Pending=10

JOB          ACTIVE  FAILED_PODS  STATE
kai-a/job-a  10      0            Running/Waiting
kai-a/job-b  10      0            Running/Waiting
```

10:41:21 submitted kai-a/job-a queue=team-a replicas=10 gpu/pod=4 prio=train
10:41:21 submitted kai-a/job-b queue=team-a replicas=10 gpu/pod=4 prio=train
### 2026-12-29T10:42:06Z trial 2, 45s 후: 한 Job만 Pod 10개 Running, 다른 Job은 Pod 0개 Running이어야 함

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              40             64         -1
team-a                40             32         64
team-b                0              16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                       QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-job-a-d693ac86-0ac0-4a1c-b838-28777495a198  team-a  train     10   -
kai-a      pg-job-b-5ec55bed-18ee-4f3c-9d63-ca2c73b9f39f  team-a  train     10   UnschedulableOnNodePool:Unschedulable:OverLimit: team-a quota has reached the allowable limit of GPUs. Limit

job-a: Running=10
job-b: Pending=10

JOB          ACTIVE  FAILED_PODS  STATE
kai-a/job-a  10      0            Running/Waiting
kai-a/job-b  10      0            Running/Waiting
```

10:42:17 submitted kai-a/job-a queue=team-a replicas=10 gpu/pod=4 prio=train
10:42:17 submitted kai-a/job-b queue=team-a replicas=10 gpu/pod=4 prio=train
### 2026-12-29T10:43:02Z trial 3, 45s 후: 한 Job만 Pod 10개 Running, 다른 Job은 Pod 0개 Running이어야 함

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              40             64         -1
team-a                40             32         64
team-b                0              16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                       QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-job-a-26b2f722-225e-429c-92c4-2dcdd0988658  team-a  train     10   -
kai-a      pg-job-b-360fe36e-791b-4ab8-b110-314cf7d977a1  team-a  train     10   UnschedulableOnNodePool:Unschedulable:OverLimit: team-a quota has reached the allowable limit of GPUs. Limit

job-a: Running=10
job-b: Pending=10

JOB          ACTIVE  FAILED_PODS  STATE
kai-a/job-a  10      0            Running/Waiting
kai-a/job-b  10      0            Running/Waiting
```

