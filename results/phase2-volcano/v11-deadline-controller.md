## V11. 마감 시각 기반 우선순위 올리기 controller (Volcano)

B, C가 deserved를 채우고 A가 vc-low 2개로 32를 채운다. A가 vc-low Job 2개를 더 제출한다(자리가 없어 Pending).
- a-urgent: annotation example.com/deadline = 지금 + 5분
- a-later: annotation example.com/deadline = 지금 + 5일
controller(BACKEND=volcano, HIGH_WITHIN=600초)가 a-urgent의 PodGroup만 vc-high로 올려야 하고, 그 결과 a-1 또는 a-2가 선점되어야 한다.

16:49:50 submitted vc-b/b-1 queue=team-b replicas=2 gpu/pod=8 prio=vc-normal
16:49:51 submitted vc-c/c-1 queue=team-c replicas=2 gpu/pod=8 prio=vc-normal
16:49:53 submitted vc-a/a-1 queue=team-a replicas=2 gpu/pod=8 prio=vc-low
16:49:54 submitted vc-a/a-2 queue=team-a replicas=2 gpu/pod=8 prio=vc-low
16:50:35 submitted vc-a/a-urgent queue=team-a replicas=2 gpu/pod=8 prio=vc-low
16:50:37 submitted vc-a/a-later queue=team-a replicas=2 gpu/pod=8 prio=vc-low
### 2026-12-29T16:51:07Z controller 실행 전

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  32             32        0        0        0
team-b  16             16        0        0        0
team-c  16             16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       a-1       team-a  vc-low     Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-2       team-a  vc-low     Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-urgent  team-a  vc-low     Inqueue  0        2    Unschedulable:NotEnoughResources
vc-a       a-later   team-a  vc-low     Inqueue  0        2    Unschedulable:NotEnoughResources
vc-b       b-1       team-b  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-c       c-1       team-c  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled

a-1: Running=2
a-2: Running=2
a-later: Pending=2
a-urgent: Pending=2
b-1: Running=2
c-1: Running=2

JOB            ACTIVE  FAILED_PODS  STATE
vc-a/a-1       2       0            Running/Waiting
vc-a/a-2       2       0            Running/Waiting
vc-a/a-later   2       0            Running/Waiting
vc-a/a-urgent  2       0            Running/Waiting
vc-b/b-1       2       0            Running/Waiting
vc-c/c-1       2       0            Running/Waiting
```

```
16:51:12 vc-a/a-urgent: 남은 시간 267s, 우선순위 vc-low → vc-high (volcano)
```
### 2026-12-29T16:52:27Z controller 실행 75초 후: a-urgent가 vc-high로 Running, a-later는 vc-low로 Pending이어야 함

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  32             32        0        0        0
team-b  16             16        0        0        0
team-c  16             16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       a-1       team-a  vc-low     Unknown  1        2    Unschedulable:NotEnoughResources
vc-a       a-2       team-a  vc-low     Unknown  1        2    Unschedulable:NotEnoughResources
vc-a       a-urgent  team-a  vc-high    Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-later   team-a  vc-low     Inqueue  0        2    Unschedulable:NotEnoughResources
vc-b       b-1       team-b  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled
vc-c       c-1       team-c  vc-normal  Running  2        2    Scheduled:tasks in gang are ready to be scheduled

a-1: Pending=1 Running=1
a-2: Pending=1 Running=1
a-later: Pending=2
a-urgent: Running=2
b-1: Running=2
c-1: Running=2

JOB            ACTIVE  FAILED_PODS  STATE
vc-a/a-1       2       1            Running/Waiting
vc-a/a-2       2       1            Running/Waiting
vc-a/a-later   2       0            Running/Waiting
vc-a/a-urgent  2       0            Running/Waiting
vc-b/b-1       2       0            Running/Waiting
vc-c/c-1       2       0            Running/Waiting
```

```
Evict              a-1                preempt
Evict              a-1-0-q5b84        Pod is evicted, because of preempt
Evict              a-2-0-c2r4p        Pod is evicted, because of preempt
Evict              a-2                preempt
```
