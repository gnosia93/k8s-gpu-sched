## KV1. 노드 부족 + TAS 없는 Kueue flavor (S5c와 같은 조건)

cordon: node/ip-192-168-100-32.ap-northeast-2.compute.internal (실제 GPU 56, 쿼터 64)

12:07:21 submitted team-x/big-1 lq=lq-notas replicas=8 gpu/pod=8 prio=normal (scheduler=volcano)
### 2026-12-29T12:08:21Z 60s 후: Kueue는 Admitted, Volcano는 하나도 bind하지 않아야 함 (Running 0)

```
NAMESPACE  WORKLOAD         STATE     CONDITIONS
team-x     job-big-1-47c9f  Admitted  QuotaReserved=True:QuotaReserved,PodsReady=False:WaitForStart

PODGROUP      PHASE    RUNNING  MIN  LAST_CONDITION
team-x/big-1  Inqueue  0        8    Unschedulable:NotEnoughResources

team-x/big-1: Pending=8
```

### 2026-12-29T12:10:03Z 160s 후: waitForPodsReady timeout 후 처리

```
NAMESPACE  WORKLOAD         STATE     CONDITIONS
team-x     job-big-1-47c9f  Admitted  QuotaReserved=True:QuotaReserved,Evicted=False:QuotaReserved,PodsReady=False:WaitForStart

PODGROUP      PHASE    RUNNING  MIN  LAST_CONDITION
team-x/big-1  Inqueue  0        8    Unschedulable:NotEnoughResources

team-x/big-1: Pending=8
```

QuotaReserved                  Quota reserved in ClusterQueue cq-notas, wait time since queued was 1s
Admitted                       Admitted by ClusterQueue cq-notas, wait time since reservation was 0s
EvictedDueToPodsReadyTimeout   Exceeded the PodsReady timeout team-x/job-big-1-47c9f
QuotaReserved                  Quota reserved in ClusterQueue cq-notas, wait time since queued was 0s
Admitted                       Admitted by ClusterQueue cq-notas, wait time since reservation was 0s
uncordon: node/ip-192-168-100-32.ap-northeast-2.compute.internal
