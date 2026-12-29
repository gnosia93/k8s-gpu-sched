## KV2. Kueue를 거치지 않은 GPU Pod와의 경합 (S7과 같은 조건, TAS flavor)

| trial | Kueue Job Running | Kueue Job Pending | 일반 Pod | 결과 |
|---|---|---|---|---|
| 1 | 0 | 8 | Running | 일반 Pod가 먼저 들어가서 Volcano가 bind 보류 (낭비 없음) |
| 2 | 0 | 8 | Running | 일반 Pod가 먼저 들어가서 Volcano가 bind 보류 (낭비 없음) |
| 3 | 0 | 8 | Running | 일반 Pod가 먼저 들어가서 Volcano가 bind 보류 (낭비 없음) |

### 2026-12-29T12:12:49Z 마지막 trial 상태

```
NAMESPACE  WORKLOAD         STATE     CONDITIONS
team-a     job-big-1-2d6b5  Admitted  QuotaReserved=True:QuotaReserved,PodsReady=False:WaitForStart

PODGROUP      PHASE    RUNNING  MIN  LAST_CONDITION
team-a/big-1  Inqueue  0        8    Unschedulable:NotEnoughResources

team-a/big-1: Pending=8
rogue pod: rogue-1 Running
```

