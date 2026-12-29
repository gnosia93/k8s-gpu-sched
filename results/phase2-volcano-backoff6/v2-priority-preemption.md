## V2. 같은 Queue 안 우선순위 선점 (preempt action)

B, C가 deserved를 채우고, A가 vc-low 2개로 32를 채운 뒤 vc-high 1개(16 GPU)를 제출한다.

10:25:06 submitted vc-b/b-1 queue=team-b replicas=2 gpu/pod=8 prio=vc-normal
10:25:07 submitted vc-c/c-1 queue=team-c replicas=2 gpu/pod=8 prio=vc-normal
10:25:08 submitted vc-a/a-low-1 queue=team-a replicas=2 gpu/pod=8 prio=vc-low
10:25:10 submitted vc-a/a-low-2 queue=team-a replicas=2 gpu/pod=8 prio=vc-low
### 2026-12-29T10:25:55Z high 제출 전

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  32             32        0        0        0
team-b  16             16        0        0        0
team-c  16             16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       a-low-1   team-a  vc-low     Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-low-2   team-a  vc-low     Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-1       team-b  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-c       c-1       team-c  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled

a-low-1: Running=2
a-low-2: Running=2
b-1: Running=2
c-1: Running=2

JOB           ACTIVE  FAILED_PODS  STATE
vc-a/a-low-1  2       0            Running/Waiting
vc-a/a-low-2  2       0            Running/Waiting
vc-b/b-1      2       0            Running/Waiting
vc-c/c-1      2       0            Running/Waiting
```

10:25:58 submitted vc-a/a-high-1 queue=team-a replicas=2 gpu/pod=8 prio=vc-high
### 2026-12-29T10:26:58Z high 제출 60s 후

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  32             32        0        0        0
team-b  16             16        0        0        0
team-c  16             16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       a-low-1   team-a  vc-low     Inqueue  0        2    Unschedulable:NotEnoughResources
vc-a       a-low-2   team-a  vc-low     Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-high-1  team-a  vc-high    Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-1       team-b  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-c       c-1       team-c  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled

a-high-1: Running=2
a-low-1: Pending=2
a-low-2: Running=2
b-1: Running=2
c-1: Running=2

JOB            ACTIVE  FAILED_PODS  STATE
vc-a/a-high-1  2       0            Running/Waiting
vc-a/a-low-1   2       2            Running/Waiting
vc-a/a-low-2   2       0            Running/Waiting
vc-b/b-1       2       0            Running/Waiting
vc-c/c-1       2       0            Running/Waiting
```

### 2026-12-29T10:28:59Z high 제출 180s 후

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  32             32        0        0        0
team-b  16             16        0        0        0
team-c  16             16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       a-low-1   team-a  vc-low     Inqueue  0        2    Unschedulable:NotEnoughResources
vc-a       a-low-2   team-a  vc-low     Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-high-1  team-a  vc-high    Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-1       team-b  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-c       c-1       team-c  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled

a-high-1: Running=2
a-low-1: Pending=2
a-low-2: Running=2
b-1: Running=2
c-1: Running=2

JOB            ACTIVE  FAILED_PODS  STATE
vc-a/a-high-1  2       0            Running/Waiting
vc-a/a-low-1   2       2            Running/Waiting
vc-a/a-low-2   2       0            Running/Waiting
vc-b/b-1       2       0            Running/Waiting
vc-c/c-1       2       0            Running/Waiting
```

Evict 이벤트:
```
a-low-1           preempt
a-low-1           preempt
a-low-2-0-78ngj   Pod is evicted, because of preempt
a-low-2           preempt
Evict                  a-low-1            preempt
Evict                  a-low-1            preempt
Evict                  a-low-2-0-78ngj    Pod is evicted, because of preempt
Evict                  a-low-2            preempt
```
