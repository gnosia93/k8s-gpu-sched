## V9. 실행 중 우선순위 올리기 (Volcano)

B, C가 deserved를 채우고 A가 vc-low 2개로 32를 채운 뒤 vc-low 1개(a-3)를 더 제출한다(자리가 없어 Pending).
a-3의 PodGroup `spec.priorityClassName`을 vc-high로 바꾼다. Pod의 `spec.priority`는 바꿀 수 없으므로 PodGroup만 바꾼다.

14:48:01 submitted vc-b/b-1 queue=team-b replicas=2 gpu/pod=8 prio=vc-normal
14:48:03 submitted vc-c/c-1 queue=team-c replicas=2 gpu/pod=8 prio=vc-normal
14:48:04 submitted vc-a/a-1 queue=team-a replicas=2 gpu/pod=8 prio=vc-low
14:48:05 submitted vc-a/a-2 queue=team-a replicas=2 gpu/pod=8 prio=vc-low
14:48:47 submitted vc-a/a-3 queue=team-a replicas=2 gpu/pod=8 prio=vc-low
### 2026-12-29T14:49:17Z 변경 전: a-3 Pending

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  32             32        0        0        0
team-b  16             16        0        0        0
team-c  16             16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       a-1       team-a  vc-low     Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-2       team-a  vc-low     Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-3       team-a  vc-low     Inqueue  0        2    Unschedulable:NotEnoughResources
vc-b       b-1       team-b  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-c       c-1       team-c  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled

a-1: Running=2
a-2: Running=2
a-3: Pending=2
b-1: Running=2
c-1: Running=2

JOB       ACTIVE  FAILED_PODS  STATE
vc-a/a-1  2       0            Running/Waiting
vc-a/a-2  2       0            Running/Waiting
vc-a/a-3  2       0            Running/Waiting
vc-b/b-1  2       0            Running/Waiting
vc-c/c-1  2       0            Running/Waiting
```

kubectl patch podgroup a-3 spec.priorityClassName=vc-high (14:49:18)
    podgroup.scheduling.volcano.sh/a-3 patched
15초 뒤 PodGroup priorityClassName: vc-high
### 2026-12-29T14:50:34Z 변경 75초 후: a-3이 a-1 또는 a-2를 선점했는가

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  32             32        0        0        0
team-b  16             16        0        0        0
team-c  16             16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       a-1       team-a  vc-low     Unknown  1        2    Unschedulable:NotEnoughResources
vc-a       a-2       team-a  vc-low     Unknown  1        2    Unschedulable:NotEnoughResources
vc-a       a-3       team-a  vc-high    Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-1       team-b  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-c       c-1       team-c  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled

a-1: Pending=1 Running=1
a-2: Pending=1 Running=1
a-3: Running=2
b-1: Running=2
c-1: Running=2

JOB       ACTIVE  FAILED_PODS  STATE
vc-a/a-1  2       1            Running/Waiting
vc-a/a-2  2       1            Running/Waiting
vc-a/a-3  2       0            Running/Waiting
vc-b/b-1  2       0            Running/Waiting
vc-c/c-1  2       0            Running/Waiting
```

### 2026-12-29T14:51:35Z 변경 135초 후

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  32             32        0        0        0
team-b  16             16        0        0        0
team-c  16             16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       a-1       team-a  vc-low     Unknown  1        2    Unschedulable:NotEnoughResources
vc-a       a-2       team-a  vc-low     Unknown  1        2    Unschedulable:NotEnoughResources
vc-a       a-3       team-a  vc-high    Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-1       team-b  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-c       c-1       team-c  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled

a-1: Pending=1 Running=1
a-2: Pending=1 Running=1
a-3: Running=2
b-1: Running=2
c-1: Running=2

JOB       ACTIVE  FAILED_PODS  STATE
vc-a/a-1  2       1            Running/Waiting
vc-a/a-2  2       1            Running/Waiting
vc-a/a-3  2       0            Running/Waiting
vc-b/b-1  2       0            Running/Waiting
vc-c/c-1  2       0            Running/Waiting
```

```
Evict              a-2                                             preempt
Evict              a-2-0-2kggx                                     Pod is evicted, because of preempt
Evict              a-1-1-bs89l                                     Pod is evicted, because of preempt
Evict              a-1                                             preempt
```
