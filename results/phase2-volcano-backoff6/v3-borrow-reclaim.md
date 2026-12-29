## V3. Queue 간 빌려 쓰기와 회수 (capacity 플러그인, reclaim action)

B, C가 비어 있을 때 A가 16 GPU Job 4개(64 GPU)를 제출한다. 이어서 B가 16 GPU Job 1개를 제출한다.

10:29:25 submitted vc-a/a-1 queue=team-a replicas=2 gpu/pod=8 prio=vc-normal
10:29:28 submitted vc-a/a-2 queue=team-a replicas=2 gpu/pod=8 prio=vc-normal
10:29:32 submitted vc-a/a-3 queue=team-a replicas=2 gpu/pod=8 prio=vc-normal
10:29:35 submitted vc-a/a-4 queue=team-a replicas=2 gpu/pod=8 prio=vc-normal
### 2026-12-29T10:30:22Z A가 빌려 쓰는 상태

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  64             32        0        0        0
team-b  0              16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       a-1       team-a  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-2       team-a  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-3       team-a  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-4       team-a  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled

a-1: Running=2
a-2: Running=2
a-3: Running=2
a-4: Running=2

JOB       ACTIVE  FAILED_PODS  STATE
vc-a/a-1  2       0            Running/Waiting
vc-a/a-2  2       0            Running/Waiting
vc-a/a-3  2       0            Running/Waiting
vc-a/a-4  2       0            Running/Waiting
```

10:30:25 submitted vc-b/b-1 queue=team-b replicas=2 gpu/pod=8 prio=vc-normal
### 2026-12-29T10:31:25Z B 제출 60s 후 (A가 빌린 GPU 회수)

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  48             32        0        0        0
team-b  16             16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       a-1       team-a  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-2       team-a  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-3       team-a  vc-normal  Unknown  1        2    Unschedulable:NotEnoughResources
vc-a       a-4       team-a  vc-normal  Unknown  1        2    Unschedulable:NotEnoughResources
vc-b       b-1       team-b  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled

a-1: Running=2
a-2: Running=2
a-3: Pending=1 Running=1
a-4: Pending=1 Running=1
b-1: Running=2

JOB       ACTIVE  FAILED_PODS  STATE
vc-a/a-1  2       0            Running/Waiting
vc-a/a-2  2       0            Running/Waiting
vc-a/a-3  2       1            Running/Waiting
vc-a/a-4  2       1            Running/Waiting
vc-b/b-1  2       0            Running/Waiting
```

### 2026-12-29T10:33:26Z B 제출 180s 후

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  48             32        0        0        0
team-b  16             16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       a-1       team-a  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-2       team-a  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-3       team-a  vc-normal  Unknown  1        2    Unschedulable:NotEnoughResources
vc-a       a-4       team-a  vc-normal  Unknown  1        2    Unschedulable:NotEnoughResources
vc-b       b-1       team-b  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled

a-1: Running=2
a-2: Running=2
a-3: Pending=1 Running=1
a-4: Pending=1 Running=1
b-1: Running=2

JOB       ACTIVE  FAILED_PODS  STATE
vc-a/a-1  2       0            Running/Waiting
vc-a/a-2  2       0            Running/Waiting
vc-a/a-3  2       1            Running/Waiting
vc-a/a-4  2       1            Running/Waiting
vc-b/b-1  2       0            Running/Waiting
```

