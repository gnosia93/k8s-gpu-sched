## V4. 공정 분배

C는 비어 있고, A가 GPU 8짜리 짧은 Job(Pod 1개, 90초) 12개를 먼저 제출하고 30초 뒤 B가 12개를 제출한다.

10:17:09 submitted vc-a/a-7 queue=team-a replicas=1 gpu/pod=8 prio=vc-normal
10:17:09 submitted vc-a/a-5 queue=team-a replicas=1 gpu/pod=8 prio=vc-normal
10:17:10 submitted vc-a/a-10 queue=team-a replicas=1 gpu/pod=8 prio=vc-normal
10:17:10 submitted vc-a/a-9 queue=team-a replicas=1 gpu/pod=8 prio=vc-normal
10:17:10 submitted vc-a/a-3 queue=team-a replicas=1 gpu/pod=8 prio=vc-normal
10:17:10 submitted vc-a/a-1 queue=team-a replicas=1 gpu/pod=8 prio=vc-normal
10:17:10 submitted vc-a/a-6 queue=team-a replicas=1 gpu/pod=8 prio=vc-normal
10:17:10 submitted vc-a/a-11 queue=team-a replicas=1 gpu/pod=8 prio=vc-normal
10:17:10 submitted vc-a/a-8 queue=team-a replicas=1 gpu/pod=8 prio=vc-normal
10:17:10 submitted vc-a/a-4 queue=team-a replicas=1 gpu/pod=8 prio=vc-normal
10:17:10 submitted vc-a/a-2 queue=team-a replicas=1 gpu/pod=8 prio=vc-normal
10:17:10 submitted vc-a/a-12 queue=team-a replicas=1 gpu/pod=8 prio=vc-normal
10:17:46 submitted vc-b/b-3 queue=team-b replicas=1 gpu/pod=8 prio=vc-normal
10:17:46 submitted vc-b/b-9 queue=team-b replicas=1 gpu/pod=8 prio=vc-normal
10:17:46 submitted vc-b/b-6 queue=team-b replicas=1 gpu/pod=8 prio=vc-normal
10:17:46 submitted vc-b/b-5 queue=team-b replicas=1 gpu/pod=8 prio=vc-normal
10:17:46 submitted vc-b/b-11 queue=team-b replicas=1 gpu/pod=8 prio=vc-normal
10:17:46 submitted vc-b/b-12 queue=team-b replicas=1 gpu/pod=8 prio=vc-normal
10:17:46 submitted vc-b/b-10 queue=team-b replicas=1 gpu/pod=8 prio=vc-normal
10:17:46 submitted vc-b/b-7 queue=team-b replicas=1 gpu/pod=8 prio=vc-normal
10:17:46 submitted vc-b/b-8 queue=team-b replicas=1 gpu/pod=8 prio=vc-normal
10:17:46 submitted vc-b/b-1 queue=team-b replicas=1 gpu/pod=8 prio=vc-normal
10:17:46 submitted vc-b/b-4 queue=team-b replicas=1 gpu/pod=8 prio=vc-normal
10:17:46 submitted vc-b/b-2 queue=team-b replicas=1 gpu/pod=8 prio=vc-normal
### 2026-12-29T10:18:16Z B 제출 30s 후

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  32             32        0        0        0
team-b  32             16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE      RUNNING  MIN  LAST_CONDITION
vc-a       a-3       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-7       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-8       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-1       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-10      team-a  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-11      team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-12      team-a  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-2       team-a  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-4       team-a  vc-normal  Inqueue    0        1    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-5       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-6       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-9       team-a  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-1       team-b  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-10      team-b  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-11      team-b  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-12      team-b  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-2       team-b  vc-normal  Pending    0        1    Unschedulable:NotEnoughResources
vc-b       b-3       team-b  vc-normal  Inqueue    0        1    Unschedulable:NotEnoughResources
vc-b       b-4       team-b  vc-normal  Inqueue    0        1    Unschedulable:NotEnoughResources
vc-b       b-5       team-b  vc-normal  Inqueue    0        1    Unschedulable:NotEnoughResources
vc-b       b-6       team-b  vc-normal  Pending    0        1    Unschedulable:NotEnoughResources
vc-b       b-7       team-b  vc-normal  Inqueue    0        1    Unschedulable:NotEnoughResources
vc-b       b-8       team-b  vc-normal  Pending    0        1    Unschedulable:NotEnoughResources
vc-b       b-9       team-b  vc-normal  Pending    0        1    Unschedulable:NotEnoughResources

a-10: Running=1
a-12: Running=1
a-2: Running=1
a-9: Running=1
b-1: Running=1
b-10: Running=1
b-11: Running=1
b-12: Running=1
b-2: Pending=1
b-3: Pending=1
b-4: Pending=1
b-5: Pending=1
b-6: Pending=1
b-7: Pending=1
b-8: Pending=1
b-9: Pending=1
```

### 2026-12-29T10:19:47Z B 제출 120s 후

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  0              32        0        0        0
team-b  64             16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE      RUNNING  MIN  LAST_CONDITION
vc-a       a-3       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-7       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-8       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-1       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-10      team-a  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-11      team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-12      team-a  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-2       team-a  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-4       team-a  vc-normal  Inqueue    0        1    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-5       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-6       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-9       team-a  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-1       team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-10      team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-11      team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-12      team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-2       team-b  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-3       team-b  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-4       team-b  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-5       team-b  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-6       team-b  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-7       team-b  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-8       team-b  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-9       team-b  vc-normal  Running    1        1    Scheduled:tasks in gang are ready to be scheduled

a-10: Succeeded=1
a-12: Succeeded=1
a-2: Succeeded=1
a-9: Succeeded=1
b-1: Succeeded=1
b-10: Succeeded=1
b-11: Succeeded=1
b-12: Succeeded=1
b-2: Running=1
b-3: Running=1
b-4: Running=1
b-5: Running=1
b-6: Running=1
b-7: Running=1
b-8: Running=1
b-9: Running=1
```

### 2026-12-29T10:21:48Z B 제출 240s 후

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  0              32        0        0        0
team-b  0              16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE      RUNNING  MIN  LAST_CONDITION
vc-a       a-3       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-7       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-8       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-1       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-10      team-a  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-11      team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-12      team-a  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-2       team-a  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-4       team-a  vc-normal  Inqueue    0        1    Scheduled:tasks in gang are ready to be scheduled
vc-a       a-5       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-6       team-a  vc-normal  Completed  0        1    Unschedulable:NotEnoughResources
vc-a       a-9       team-a  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-1       team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-10      team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-11      team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-12      team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-2       team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-3       team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-4       team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-5       team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-6       team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-7       team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-8       team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled
vc-b       b-9       team-b  vc-normal  Completed  0        1    Scheduled:tasks in gang are ready to be scheduled

a-10: Succeeded=1
a-12: Succeeded=1
a-2: Succeeded=1
a-9: Succeeded=1
b-1: Succeeded=1
b-10: Succeeded=1
b-11: Succeeded=1
b-12: Succeeded=1
b-2: Succeeded=1
b-3: Succeeded=1
b-4: Succeeded=1
b-5: Succeeded=1
b-6: Succeeded=1
b-7: Succeeded=1
b-8: Succeeded=1
b-9: Succeeded=1
```

