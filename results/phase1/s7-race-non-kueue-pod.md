## S7. Kueue를 거치지 않은 GPU Pod와의 경합 (TAS flavor)

GPU 64장이 모두 비어 있을 때 Kueue Job(Pod 8 x GPU 8 = 64)을 제출하고, 바로 이어서 Kueue를 거치지 않은 일반 Pod(GPU 8)를 만든다.

| trial | Kueue Job Running | Kueue Job Pending | 일반 Pod | 결과 |
|---|---|---|---|---|
| 1 | 7 | 1 | Running | **일반 Pod가 자리를 차지해 gang이 깨짐** |
| 2 | 7 | 1 | Running | **일반 Pod가 자리를 차지해 gang이 깨짐** |
| 3 | 7 | 1 | Running | **일반 Pod가 자리를 차지해 gang이 깨짐** |

### 2026-12-29T11:38:16Z 마지막 trial 상태

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     64        32            0        1
cq-team-b     0         0             0        0
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD         PRIORITY  STATE     REASON
team-a     job-big-1-1811f  normal    Admitted  QuotaReserved=True:QuotaReserved
```

