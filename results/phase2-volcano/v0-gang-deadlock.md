## V0. Phase 0 deadlock 조건 (Job 2개, Pod 10 x GPU 4 = 40 GPU)을 Volcano gang으로

10:09:30 submitted vc-a/job-a queue=team-a replicas=10 gpu/pod=4 prio=vc-normal
10:09:30 submitted vc-a/job-b queue=team-a replicas=10 gpu/pod=4 prio=vc-normal
### 2026-12-29T10:10:15Z trial 1, 45s 후: 한 Job만 Pod 10개 Running, 다른 Job은 Pod 0개 Running이어야 함

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  40             32        0        0        0
team-b  0              16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       job-a     team-a  vc-normal  Running  10       10   Scheduled:tasks in gang are ready to be scheduled
vc-a       job-b     team-a  vc-normal  Pending  0        10   Unschedulable:NotEnoughResources

job-a: Running=10
job-b: Pending=10
```

10:10:26 submitted vc-a/job-a queue=team-a replicas=10 gpu/pod=4 prio=vc-normal
10:10:26 submitted vc-a/job-b queue=team-a replicas=10 gpu/pod=4 prio=vc-normal
### 2026-12-29T10:11:11Z trial 2, 45s 후: 한 Job만 Pod 10개 Running, 다른 Job은 Pod 0개 Running이어야 함

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  40             32        0        0        0
team-b  0              16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       job-a     team-a  vc-normal  Running  10       10   Scheduled:tasks in gang are ready to be scheduled
vc-a       job-b     team-a  vc-normal  Pending  0        10   Unschedulable:NotEnoughResources

job-a: Running=10
job-b: Pending=10
```

10:11:22 submitted vc-a/job-b queue=team-a replicas=10 gpu/pod=4 prio=vc-normal
10:11:22 submitted vc-a/job-a queue=team-a replicas=10 gpu/pod=4 prio=vc-normal
### 2026-12-29T10:12:07Z trial 3, 45s 후: 한 Job만 Pod 10개 Running, 다른 Job은 Pod 0개 Running이어야 함

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  40             32        0        0        0
team-b  0              16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       job-a     team-a  vc-normal  Running  10       10   Scheduled:tasks in gang are ready to be scheduled
vc-a       job-b     team-a  vc-normal  Pending  0        10   Unschedulable:NotEnoughResources

job-a: Running=10
job-b: Pending=10
```

