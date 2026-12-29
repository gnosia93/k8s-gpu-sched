## K2. 같은 Queue 안 우선순위 선점 (build-preemptible 75 > train 50)

B, C가 deserved를 채우고, A가 train 2개로 32를 채운 뒤 build-preemptible 1개(16 GPU)를 제출한다.

10:43:25 submitted kai-b/b-1 queue=team-b replicas=2 gpu/pod=8 prio=train
10:43:26 submitted kai-c/c-1 queue=team-c replicas=2 gpu/pod=8 prio=train
10:43:27 submitted kai-a/a-low-1 queue=team-a replicas=2 gpu/pod=8 prio=train
10:43:27 submitted kai-a/a-low-2 queue=team-a replicas=2 gpu/pod=8 prio=train
### 2026-12-29T10:44:12Z high 제출 전

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                32             32         64
team-b                16             16         64
team-c                16             16         64

NAMESPACE  PODGROUP                                         QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-a-low-1-80780cf6-beec-4d2d-8d4f-d310fc789e80  team-a  train     2    -
kai-a      pg-a-low-2-49a290d0-8586-467a-9b68-065ea3887e86  team-a  train     2    -
kai-b      pg-b-1-9fbb4624-59ed-4434-833c-933bd46f401c      team-b  train     2    -
kai-c      pg-c-1-ac5adacf-1424-4c37-8fbc-e7fb7790388b      team-c  train     2    -

a-low-1: Running=2
a-low-2: Running=2
b-1: Running=2
c-1: Running=2

JOB            ACTIVE  FAILED_PODS  STATE
kai-a/a-low-1  2       0            Running/Waiting
kai-a/a-low-2  2       0            Running/Waiting
kai-b/b-1      2       0            Running/Waiting
kai-c/c-1      2       0            Running/Waiting
```

10:44:14 submitted kai-a/a-high-1 queue=team-a replicas=2 gpu/pod=8 prio=build-preemptible
### 2026-12-29T10:45:14Z high 제출 60s 후

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                32             32         64
team-b                16             16         64
team-c                16             16         64

NAMESPACE  PODGROUP                                          QUEUE   PRIORITY           MIN  LAST_CONDITION
kai-a      pg-a-low-1-80780cf6-beec-4d2d-8d4f-d310fc789e80   team-a  train              2    -
kai-a      pg-a-low-2-49a290d0-8586-467a-9b68-065ea3887e86   team-a  train              2    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were found for 0 pods while 2 are requi
kai-a      pg-a-high-1-0119f9f9-7d17-4629-98f9-e1b702314081  team-a  build-preemptible  2    -
kai-b      pg-b-1-9fbb4624-59ed-4434-833c-933bd46f401c       team-b  train              2    -
kai-c      pg-c-1-ac5adacf-1424-4c37-8fbc-e7fb7790388b       team-c  train              2    -

a-high-1: Running=2
a-low-1: Running=2
a-low-2: Pending=2
b-1: Running=2
c-1: Running=2

JOB             ACTIVE  FAILED_PODS  STATE
kai-a/a-high-1  2       0            Running/Waiting
kai-a/a-low-1   2       0            Running/Waiting
kai-a/a-low-2   2       2            Running/Waiting
kai-b/b-1       2       0            Running/Waiting
kai-c/c-1       2       0            Running/Waiting
```

### 2026-12-29T10:47:16Z high 제출 180s 후

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                32             32         64
team-b                16             16         64
team-c                16             16         64

NAMESPACE  PODGROUP                                          QUEUE   PRIORITY           MIN  LAST_CONDITION
kai-a      pg-a-low-1-80780cf6-beec-4d2d-8d4f-d310fc789e80   team-a  train              2    -
kai-a      pg-a-low-2-49a290d0-8586-467a-9b68-065ea3887e86   team-a  train              2    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were found for 0 pods while 2 are requi
kai-a      pg-a-high-1-0119f9f9-7d17-4629-98f9-e1b702314081  team-a  build-preemptible  2    -
kai-b      pg-b-1-9fbb4624-59ed-4434-833c-933bd46f401c       team-b  train              2    -
kai-c      pg-c-1-ac5adacf-1424-4c37-8fbc-e7fb7790388b       team-c  train              2    -

a-high-1: Running=2
a-low-1: Running=2
a-low-2: Pending=2
b-1: Running=2
c-1: Running=2

JOB             ACTIVE  FAILED_PODS  STATE
kai-a/a-high-1  2       0            Running/Waiting
kai-a/a-low-1   2       0            Running/Waiting
kai-a/a-low-2   2       2            Running/Waiting
kai-b/b-1       2       0            Running/Waiting
kai-c/c-1       2       0            Running/Waiting
```

Evict 이벤트:
```
OBJ                                               MSG
pg-a-low-2-49a290d0-8586-467a-9b68-065ea3887e86   Pod kai-a/a-low-2-1-ckbhr was preempted by higher priority workload kai-a/pg-a-high-1-0119f9f9-7d17-4629-98f9-e1b702314081
pg-a-low-2-49a290d0-8586-467a-9b68-065ea3887e86   Pod kai-a/a-low-2-0-d5lsb was preempted by higher priority workload kai-a/pg-a-high-1-0119f9f9-7d17-4629-98f9-e1b702314081
Evict               pg-a-low-2-49a290d0-8586-467a-9b68-065ea3887e86   Pod kai-a/a-low-2-1-ckbhr was preempted by higher priority workload kai-a/pg-a-high-1-0119f9f9-7d17-4629-98f9-e1b702314081
Evict               pg-a-low-2-49a290d0-8586-467a-9b68-065ea3887e86   Pod kai-a/a-low-2-0-d5lsb was preempted by higher priority workload kai-a/pg-a-high-1-0119f9f9-7d17-4629-98f9-e1b702314081
```
