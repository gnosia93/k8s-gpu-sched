## S4. Fair Sharing

C는 비어 있고, A와 B가 GPU 8짜리 짧은 Job(Pod 1개, 90초)을 계속 제출한다. A가 먼저 대량 제출하고 B가 30초 뒤에 제출한다.
Fair Sharing이 켜져 있으면 C의 16 GPU가 A, B 쪽으로 share 기준에 맞게 나뉘어야 한다.

09:49:19 submitted team-a/a-2 replicas=1 gpu/pod=8 prio=normal
09:49:19 submitted team-a/a-4 replicas=1 gpu/pod=8 prio=normal
09:49:19 submitted team-a/a-8 replicas=1 gpu/pod=8 prio=normal
09:49:19 submitted team-a/a-9 replicas=1 gpu/pod=8 prio=normal
09:49:19 submitted team-a/a-3 replicas=1 gpu/pod=8 prio=normal
09:49:19 submitted team-a/a-7 replicas=1 gpu/pod=8 prio=normal
09:49:19 submitted team-a/a-6 replicas=1 gpu/pod=8 prio=normal
09:49:19 submitted team-a/a-1 replicas=1 gpu/pod=8 prio=normal
09:49:19 submitted team-a/a-5 replicas=1 gpu/pod=8 prio=normal
09:49:19 submitted team-a/a-12 replicas=1 gpu/pod=8 prio=normal
09:49:19 submitted team-a/a-10 replicas=1 gpu/pod=8 prio=normal
09:49:19 submitted team-a/a-11 replicas=1 gpu/pod=8 prio=normal
09:49:53 submitted team-b/b-9 replicas=1 gpu/pod=8 prio=normal
09:49:53 submitted team-b/b-11 replicas=1 gpu/pod=8 prio=normal
09:49:53 submitted team-b/b-5 replicas=1 gpu/pod=8 prio=normal
09:49:53 submitted team-b/b-8 replicas=1 gpu/pod=8 prio=normal
09:49:53 submitted team-b/b-1 replicas=1 gpu/pod=8 prio=normal
09:49:53 submitted team-b/b-2 replicas=1 gpu/pod=8 prio=normal
09:49:53 submitted team-b/b-10 replicas=1 gpu/pod=8 prio=normal
09:49:53 submitted team-b/b-6 replicas=1 gpu/pod=8 prio=normal
09:49:53 submitted team-b/b-12 replicas=1 gpu/pod=8 prio=normal
09:49:53 submitted team-b/b-4 replicas=1 gpu/pod=8 prio=normal
09:49:53 submitted team-b/b-7 replicas=1 gpu/pod=8 prio=normal
09:49:53 submitted team-b/b-3 replicas=1 gpu/pod=8 prio=normal
### 2026-12-29T09:50:23Z B 제출 30s 후

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     40        8             7        5
cq-team-b     24        8             9        3
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD        PRIORITY  STATE     REASON
team-a     job-a-1-940de   normal    Pending   
team-a     job-a-10-521d0  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-11-94ea6  normal    Pending   
team-a     job-a-12-e845f  normal    Pending   QuotaReserved=False:WaitingForQuota
team-a     job-a-2-57823   normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-3-68330   normal    Pending   
team-a     job-a-4-a338e   normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-5-b79d3   normal    Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:InCohortReclamation
team-a     job-a-6-47a9e   normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-7-bbad5   normal    Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:InCohortFairSharing
team-a     job-a-8-16bf4   normal    Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:InCohortReclamation
team-a     job-a-9-d885c   normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-9-e54da   normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-1-9d7a4   normal    Pending   
team-b     job-b-10-61d03  normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-11-e2588  normal    Pending   
team-b     job-b-12-79ba3  normal    Pending   
team-b     job-b-2-349c9   normal    Pending   
team-b     job-b-3-70243   normal    Pending   
team-b     job-b-4-cc272   normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-5-e9c03   normal    Pending   QuotaReserved=False:WaitingForQuota
team-b     job-b-6-1552d   normal    Pending   
team-b     job-b-7-a8d0a   normal    Pending   
team-b     job-b-8-1897a   normal    Pending   
```

### 2026-12-29T09:51:54Z B 제출 120s 후

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     40        8             2        5
cq-team-b     24        8             6        3
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD        PRIORITY  STATE     REASON
team-a     job-a-1-940de   normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-10-521d0  normal    Finished  QuotaReserved=True:QuotaReserved
team-a     job-a-11-94ea6  normal    Pending   
team-a     job-a-12-e845f  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-2-57823   normal    Finished  QuotaReserved=True:QuotaReserved
team-a     job-a-3-68330   normal    Pending   QuotaReserved=False:WaitingForQuota
team-a     job-a-4-a338e   normal    Finished  QuotaReserved=True:QuotaReserved
team-a     job-a-5-b79d3   normal    Admitted  QuotaReserved=True:QuotaReserved,Evicted=False:QuotaReserved,Preempted=False:QuotaReserved
team-a     job-a-6-47a9e   normal    Finished  QuotaReserved=True:QuotaReserved
team-a     job-a-7-bbad5   normal    Admitted  QuotaReserved=True:QuotaReserved,Evicted=False:QuotaReserved,Preempted=False:QuotaReserved
team-a     job-a-8-16bf4   normal    Admitted  QuotaReserved=True:QuotaReserved,Evicted=False:QuotaReserved,Preempted=False:QuotaReserved
team-a     job-a-9-d885c   normal    Finished  QuotaReserved=True:QuotaReserved
team-b     job-b-9-e54da   normal    Finished  QuotaReserved=True:QuotaReserved
team-b     job-b-1-9d7a4   normal    Pending   
team-b     job-b-10-61d03  normal    Finished  QuotaReserved=True:QuotaReserved
team-b     job-b-11-e2588  normal    Pending   QuotaReserved=False:WaitingForQuota
team-b     job-b-12-79ba3  normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-2-349c9   normal    Pending   
team-b     job-b-3-70243   normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-4-cc272   normal    Finished  QuotaReserved=True:QuotaReserved
team-b     job-b-5-e9c03   normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-6-1552d   normal    Pending   
team-b     job-b-7-a8d0a   normal    Pending   
team-b     job-b-8-1897a   normal    Pending   
```

### 2026-12-29T09:53:54Z B 제출 240s 후

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     16        0             0        2
cq-team-b     48        32            0        6
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD        PRIORITY  STATE     REASON
team-a     job-a-1-940de   normal    Finished  QuotaReserved=True:QuotaReserved
team-a     job-a-10-521d0  normal    Finished  QuotaReserved=True:QuotaReserved
team-a     job-a-11-94ea6  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-12-e845f  normal    Finished  QuotaReserved=True:QuotaReserved
team-a     job-a-2-57823   normal    Finished  QuotaReserved=True:QuotaReserved
team-a     job-a-3-68330   normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-4-a338e   normal    Finished  QuotaReserved=True:QuotaReserved
team-a     job-a-5-b79d3   normal    Finished  QuotaReserved=True:QuotaReserved,Evicted=False:QuotaReserved,Preempted=False:QuotaReserved
team-a     job-a-6-47a9e   normal    Finished  QuotaReserved=True:QuotaReserved
team-a     job-a-7-bbad5   normal    Finished  QuotaReserved=True:QuotaReserved,Evicted=False:QuotaReserved,Preempted=False:QuotaReserved
team-a     job-a-8-16bf4   normal    Finished  QuotaReserved=True:QuotaReserved,Evicted=False:QuotaReserved,Preempted=False:QuotaReserved
team-a     job-a-9-d885c   normal    Finished  QuotaReserved=True:QuotaReserved
team-b     job-b-9-e54da   normal    Finished  QuotaReserved=True:QuotaReserved
team-b     job-b-1-9d7a4   normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-10-61d03  normal    Finished  QuotaReserved=True:QuotaReserved
team-b     job-b-11-e2588  normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-12-79ba3  normal    Finished  QuotaReserved=True:QuotaReserved
team-b     job-b-2-349c9   normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-3-70243   normal    Finished  QuotaReserved=True:QuotaReserved
team-b     job-b-4-cc272   normal    Finished  QuotaReserved=True:QuotaReserved
team-b     job-b-5-e9c03   normal    Finished  QuotaReserved=True:QuotaReserved
team-b     job-b-6-1552d   normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-7-a8d0a   normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-8-1897a   normal    Admitted  QuotaReserved=True:QuotaReserved
```

cq-team-a weightedShare=0
cq-team-b weightedShare=500
cq-team-c weightedShare=0
