## S1. ClusterQueue 쿼터

세 팀이 동시에 자기 쿼터의 2배를 제출한다. 모두 priority=normal, Job 하나는 Pod 2 x GPU 8 = 16 GPU.

09:43:47 submitted team-a/a-4 replicas=2 gpu/pod=8 prio=normal
09:43:47 submitted team-c/c-1 replicas=2 gpu/pod=8 prio=normal
09:43:47 submitted team-a/a-1 replicas=2 gpu/pod=8 prio=normal
09:43:47 submitted team-a/a-2 replicas=2 gpu/pod=8 prio=normal
09:43:47 submitted team-b/b-2 replicas=2 gpu/pod=8 prio=normal
09:43:47 submitted team-a/a-3 replicas=2 gpu/pod=8 prio=normal
09:43:47 submitted team-c/c-2 replicas=2 gpu/pod=8 prio=normal
09:43:47 submitted team-b/b-1 replicas=2 gpu/pod=8 prio=normal
### 2026-12-29T09:44:47Z 60s 후

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     32        0             2        2
cq-team-b     16        0             1        1
cq-team-c     16        0             1        1

NAMESPACE  WORKLOAD       PRIORITY  STATE     REASON
team-a     job-a-1-f4fae  normal    Pending   QuotaReserved=False:WaitingForQuota
team-a     job-a-2-48639  normal    Pending   
team-a     job-a-3-0ca27  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-4-4b47f  normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-1-a38de  normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-2-2d385  normal    Pending   QuotaReserved=False:WaitingForQuota
team-c     job-c-1-531c2  normal    Admitted  QuotaReserved=True:QuotaReserved
team-c     job-c-2-0dc88  normal    Pending   QuotaReserved=False:WaitingForQuota
```

