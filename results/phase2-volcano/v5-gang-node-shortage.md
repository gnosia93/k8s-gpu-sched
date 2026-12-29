## V5. 실제 노드가 부족한 경우 (노드 1대 cordon, 실제 GPU 56)

A가 Pod 8 x GPU 8 = 64 GPU Job을 제출한다. Volcano gang은 8개를 모두 배치할 수 없으면 하나도 bind하지 않아야 한다.

cordon: node/ip-192-168-100-32.ap-northeast-2.compute.internal

10:22:08 submitted vc-a/big-1 queue=team-a replicas=8 gpu/pod=8 prio=vc-normal
### 2026-12-29T10:23:08Z 60s 후

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  0              32        0        0        0
team-b  0              16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       big-1     team-a  vc-normal  Inqueue  0        8    Unschedulable:NotEnoughResources

big-1: Pending=8
```

```
Unschedulable   queue resource quota insufficient: insufficient nvidia.com/gpu
Unschedulable   7/7 tasks in gang unschedulable: pod group is not ready, 10 minAvailable, 7 Pending; Pending: 7 Unschedulable
Unschedulable   10/10 tasks in gang unschedulable: pod group is not ready, 10 Pending, 10 minAvailable; Pending: 10 Unschedulable
```
uncordon: node/ip-192-168-100-32.ap-northeast-2.compute.internal
### 2026-12-29T10:23:40Z uncordon 30s 후: 8개 모두 Running이어야 함

```
QUEUE   GPU_ALLOCATED  DESERVED  RUNNING  PENDING  INQUEUE
team-a  64             32        0        0        0
team-b  0              16        0        0        0
team-c  0              16        0        0        0

NAMESPACE  PODGROUP  QUEUE   PRIORITY   PHASE    RUNNING  MIN  LAST_CONDITION
vc-a       big-1     team-a  vc-normal  Running  8        8    Scheduled:tasks in gang are ready to be scheduled

big-1: Running=8
```

