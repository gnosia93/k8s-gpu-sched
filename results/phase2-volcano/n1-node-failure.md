## N1. 실행 중 노드 장애 (drain) - Volcano

Pod 8 x GPU 8 Job(backoffLimit 6, gang minMember 8)이 Running일 때 노드 1대를 drain한다. 대체 Pod는 놓을 자리가 없다.
Kueue(S8)는 Workload 전체를 evict하고 노드가 복구될 때까지 재admission을 보류했다. 여기서는 남은 Pod 7개가 GPU를 붙잡고 있는지 본다.

12:17:08 submitted vc-a/big-1 queue=team-a replicas=8 gpu/pod=8 prio=vc-normal
### 2026-12-29T12:17:48Z drain 전

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  64             32        0        0        0
team-b  0              16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       big-1     team-a  vc-normal  Running  8        8    Scheduled:tasks in gang are ready to be scheduled

big-1: Running=8

JOB         ACTIVE  FAILED_PODS  STATE
vc-a/big-1  8       0            Running/Waiting
```

drain: ip-192-168-116-51.ap-northeast-2.compute.internal (12:17:50)
### 2026-12-29T12:18:23Z drain 30s 후

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  56             32        0        0        0
team-b  0              16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       big-1     team-a  vc-normal  Unknown  7        8    Unschedulable:NotEnoughResources

big-1: Pending=1 Running=7

JOB         ACTIVE  FAILED_PODS  STATE
vc-a/big-1  8       1            Running/Waiting
```

### 2026-12-29T12:19:24Z drain 90s 후: 남은 Pod가 GPU를 계속 붙잡고 있는가

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  56             32        0        0        0
team-b  0              16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       big-1     team-a  vc-normal  Unknown  7        8    Unschedulable:NotEnoughResources

big-1: Pending=1 Running=7

JOB         ACTIVE  FAILED_PODS  STATE
vc-a/big-1  8       1            Running/Waiting
```

```
REASON             OBJ             MSG
Unschedulable      big-1           0/8 tasks in gang unschedulable: pod group is ready, 8 Binding, 8 minAvailable
Killing            big-1-0-dhrm6   Stopping container worker
Unschedulable      big-1           0/8 tasks in gang unschedulable: pod group is not ready, 1 Failed, 7 Running, 8 minAvailable
Unschedulable      big-1           0/7 tasks in gang unschedulable: pod group is not ready, 7 Running, 8 minAvailable
FailedScheduling   big-1-0-bxk4c   Node: 0/10 nodes are unavailable: 1 node(s) were unschedulable, 9 Insufficient nvidia.com/gpu.
Unschedulable      big-1           1/8 tasks in gang unschedulable: pod group is not ready, 1 Pending, 7 Running, 8 minAvailable; Pending: 1 Unschedulable. Node: big-1-0-bxk4c: 0/10 nodes are unavailable: 1 node(s) were 
```
uncordon: ip-192-168-116-51.ap-northeast-2.compute.internal (12:19:26)
### 2026-12-29T12:20:26Z uncordon 60s 후

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  64             32        0        0        0
team-b  0              16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       big-1     team-a  vc-normal  Running  8        8    Unschedulable:NotEnoughResources

big-1: Running=8

JOB         ACTIVE  FAILED_PODS  STATE
vc-a/big-1  8       1            Running/Waiting
```

