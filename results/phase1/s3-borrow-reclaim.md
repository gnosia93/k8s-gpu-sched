## S3. Cohort borrowing / reclaim (reclaimWithinCohort: Any)

B, C가 비어 있을 때 A가 16 GPU Job 4개(64 GPU)를 제출해서 32 GPU를 빌려 쓴다. 이어서 B가 16 GPU Job 1개를 제출한다.

09:47:12 submitted team-a/a-1 replicas=2 gpu/pod=8 prio=normal
09:47:15 submitted team-a/a-2 replicas=2 gpu/pod=8 prio=normal
09:47:17 submitted team-a/a-3 replicas=2 gpu/pod=8 prio=normal
09:47:20 submitted team-a/a-4 replicas=2 gpu/pod=8 prio=normal
### 2026-12-29T09:48:07Z A가 빌려 쓰는 상태

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     64        32            0        4
cq-team-b     0         0             0        0
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD       PRIORITY  STATE     REASON
team-a     job-a-1-adf13  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-2-c8ff1  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-3-b8065  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-4-d5d82  normal    Admitted  QuotaReserved=True:QuotaReserved
```

09:48:08 submitted team-b/b-1 replicas=2 gpu/pod=8 prio=normal
### 2026-12-29T09:49:08Z B 제출 60s 후 (A가 빌린 GPU 회수)

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     48        16            1        3
cq-team-b     16        0             0        1
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD       PRIORITY  STATE     REASON
team-a     job-a-1-adf13  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-2-c8ff1  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-3-b8065  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-4-d5d82  normal    Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:InCohortReclamation
team-b     job-b-1-69024  normal    Admitted  QuotaReserved=True:QuotaReserved
```

