## K3. Queue 간 빌려 쓰기와 회수 (quota / over-quota, reclaim)

B, C가 비어 있을 때 A가 16 GPU Job 4개(64 GPU)를 제출한다. 이어서 B가 16 GPU Job 1개를 제출한다.

10:47:41 submitted kai-a/a-1 queue=team-a replicas=2 gpu/pod=8 prio=train
10:47:43 submitted kai-a/a-2 queue=team-a replicas=2 gpu/pod=8 prio=train
10:47:46 submitted kai-a/a-3 queue=team-a replicas=2 gpu/pod=8 prio=train
10:47:49 submitted kai-a/a-4 queue=team-a replicas=2 gpu/pod=8 prio=train
### 2026-12-29T10:48:36Z A가 빌려 쓰는 상태

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                64             32         64
team-b                0              16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                     QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-a-1-d46c9f34-3cd9-429e-9961-da7e891a0158  team-a  train     2    -
kai-a      pg-a-2-8905851f-877b-4cbd-9cf0-7d6c4e170c18  team-a  train     2    -
kai-a      pg-a-3-24d0bbbe-3fe8-4fcd-b0d7-8c132b74e5f5  team-a  train     2    -
kai-a      pg-a-4-d17ff193-122a-40d4-b78f-52c3cebf00c0  team-a  train     2    -

a-1: Running=2
a-2: Running=2
a-3: Running=2
a-4: Running=2

JOB        ACTIVE  FAILED_PODS  STATE
kai-a/a-1  2       0            Running/Waiting
kai-a/a-2  2       0            Running/Waiting
kai-a/a-3  2       0            Running/Waiting
kai-a/a-4  2       0            Running/Waiting
```

10:48:38 submitted kai-b/b-1 queue=team-b replicas=2 gpu/pod=8 prio=train
### 2026-12-29T10:49:38Z B 제출 60s 후 (A가 빌린 GPU 회수)

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                48             32         64
team-b                16             16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                     QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-a-1-d46c9f34-3cd9-429e-9961-da7e891a0158  team-a  train     2    -
kai-a      pg-a-2-8905851f-877b-4cbd-9cf0-7d6c4e170c18  team-a  train     2    -
kai-a      pg-a-3-24d0bbbe-3fe8-4fcd-b0d7-8c132b74e5f5  team-a  train     2    -
kai-a      pg-a-4-d17ff193-122a-40d4-b78f-52c3cebf00c0  team-a  train     2    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were found for 0 pods while 2 are requi
kai-b      pg-b-1-ab79ea77-f958-40cc-bcfa-735a2d555299  team-b  train     2    -

a-1: Running=2
a-2: Running=2
a-3: Running=2
a-4: Pending=2
b-1: Running=2

JOB        ACTIVE  FAILED_PODS  STATE
kai-a/a-1  2       0            Running/Waiting
kai-a/a-2  2       0            Running/Waiting
kai-a/a-3  2       0            Running/Waiting
kai-a/a-4  2       2            Running/Waiting
kai-b/b-1  2       0            Running/Waiting
```

### 2026-12-29T10:51:39Z B 제출 180s 후

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                48             32         64
team-b                16             16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                     QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-a-1-d46c9f34-3cd9-429e-9961-da7e891a0158  team-a  train     2    -
kai-a      pg-a-2-8905851f-877b-4cbd-9cf0-7d6c4e170c18  team-a  train     2    -
kai-a      pg-a-3-24d0bbbe-3fe8-4fcd-b0d7-8c132b74e5f5  team-a  train     2    -
kai-a      pg-a-4-d17ff193-122a-40d4-b78f-52c3cebf00c0  team-a  train     2    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were found for 0 pods while 2 are requi
kai-b      pg-b-1-ab79ea77-f958-40cc-bcfa-735a2d555299  team-b  train     2    -

a-1: Running=2
a-2: Running=2
a-3: Running=2
a-4: Pending=2
b-1: Running=2

JOB        ACTIVE  FAILED_PODS  STATE
kai-a/a-1  2       0            Running/Waiting
kai-a/a-2  2       0            Running/Waiting
kai-a/a-3  2       0            Running/Waiting
kai-a/a-4  2       2            Running/Waiting
kai-b/b-1  2       0            Running/Waiting
```

