## S2. WorkloadPriorityClass와 선점 (withinClusterQueue: LowerPriority)

B, C가 자기 쿼터를 normal로 채워 빌려 줄 GPU가 없게 한 뒤, A가 low 2개로 쿼터 32를 채운다. 이어서 A가 high 1개(16 GPU)를 제출한다.

09:45:06 submitted team-b/b-1 replicas=2 gpu/pod=8 prio=normal
09:45:07 submitted team-c/c-1 replicas=2 gpu/pod=8 prio=normal
09:45:08 submitted team-a/a-low-1 replicas=2 gpu/pod=8 prio=low
09:45:08 submitted team-a/a-low-2 replicas=2 gpu/pod=8 prio=low
### 2026-12-29T09:45:53Z high 제출 전

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     32        0             0        2
cq-team-b     16        0             0        1
cq-team-c     16        0             0        1

NAMESPACE  WORKLOAD           PRIORITY  STATE     REASON
team-a     job-a-low-1-783dd  low       Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-low-2-edba9  low       Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-1-95c98      normal    Admitted  QuotaReserved=True:QuotaReserved
team-c     job-c-1-1f289      normal    Admitted  QuotaReserved=True:QuotaReserved
```

09:45:55 submitted team-a/a-high-1 replicas=2 gpu/pod=8 prio=high
### 2026-12-29T09:46:55Z high 제출 60s 후

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     32        0             1        2
cq-team-b     16        0             0        1
cq-team-c     16        0             0        1

NAMESPACE  WORKLOAD            PRIORITY  STATE     REASON
team-a     job-a-low-1-783dd   low       Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:InClusterQueue
team-a     job-a-low-2-edba9   low       Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-high-1-410ca  high      Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-1-95c98       normal    Admitted  QuotaReserved=True:QuotaReserved
team-c     job-c-1-1f289       normal    Admitted  QuotaReserved=True:QuotaReserved
```

