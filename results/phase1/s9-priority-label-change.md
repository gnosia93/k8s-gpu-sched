## S9. Job의 kueue.x-k8s.io/priority-class label 변경

B, C가 자기 쿼터를 채워 빌려 줄 GPU가 없게 한다. A가 normal 2개(각 16 GPU)로 쿼터 32를 채우고 normal 1개를 더 제출해 Pending으로 둔다.
이후 Pending Job의 label만 high로 바꾼다. 외부 controller(데드라인, 사용량 기반)가 우선순위를 바꾸는 방식을 흉내 낸 것이다.

11:46:20 submitted team-b/b-1 replicas=2 gpu/pod=8 prio=normal
11:46:21 submitted team-c/c-1 replicas=2 gpu/pod=8 prio=normal
11:46:21 submitted team-a/a-1 replicas=2 gpu/pod=8 prio=normal
11:46:22 submitted team-a/a-2 replicas=2 gpu/pod=8 prio=normal
11:46:53 submitted team-a/a-3 replicas=2 gpu/pod=8 prio=normal
### 2026-12-29T11:47:23Z label 변경 전: a-3 Pending

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     32        0             1        2
cq-team-b     16        0             0        1
cq-team-c     16        0             0        1

NAMESPACE  WORKLOAD       PRIORITY  STATE     REASON
team-a     job-a-1-a6a25  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-2-7865c  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-3-156c6  normal    Pending   QuotaReserved=False:WaitingForQuota
team-b     job-b-1-2918c  normal    Admitted  QuotaReserved=True:QuotaReserved
team-c     job-c-1-daf4a  normal    Admitted  QuotaReserved=True:QuotaReserved
```

```
WORKLOAD       PRIORITY_CLASS  PRIORITY
job-a-1-a6a25  normal          500
job-a-2-7865c  normal          500
job-a-3-156c6  normal          500
```

11:47:24 kubectl label job a-3 kueue.x-k8s.io/priority-class=high --overwrite
### 2026-12-29T11:48:24Z label 변경 60s 후: a-3이 a-1 또는 a-2를 선점해야 함

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     32        0             1        2
cq-team-b     16        0             0        1
cq-team-c     16        0             0        1

NAMESPACE  WORKLOAD       PRIORITY  STATE     REASON
team-a     job-a-1-a6a25  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-2-7865c  normal    Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:InClusterQueue
team-a     job-a-3-156c6  high      Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-1-2918c  normal    Admitted  QuotaReserved=True:QuotaReserved
team-c     job-c-1-daf4a  normal    Admitted  QuotaReserved=True:QuotaReserved
```

```
WORKLOAD       PRIORITY_CLASS  PRIORITY
job-a-1-a6a25  normal          500
job-a-2-7865c  normal          500
job-a-3-156c6  high            1000
```

반대 방향: Admitted Job a-3을 low로 내리고 normal Job a-4를 제출한다.

11:48:25 a-3 → low
11:48:26 submitted team-a/a-4 replicas=2 gpu/pod=8 prio=normal
### 2026-12-29T11:49:26Z a-3 low 변경 + a-4 제출 60s 후: a-4가 a-3을 선점해야 함

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     32        0             2        2
cq-team-b     16        0             0        1
cq-team-c     16        0             0        1

NAMESPACE  WORKLOAD       PRIORITY  STATE     REASON
team-a     job-a-1-a6a25  normal    Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-2-7865c  normal    Admitted  QuotaReserved=True:QuotaReserved,Evicted=False:QuotaReserved,Preempted=False:QuotaReserved
team-a     job-a-3-156c6  low       Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:InClusterQueue
team-a     job-a-4-924cc  normal    Pending   QuotaReserved=False:WaitingForQuota
team-b     job-b-1-2918c  normal    Admitted  QuotaReserved=True:QuotaReserved
team-c     job-c-1-daf4a  normal    Admitted  QuotaReserved=True:QuotaReserved
```

```
WORKLOAD       PRIORITY_CLASS  PRIORITY
job-a-1-a6a25  normal          500
job-a-2-7865c  normal          500
job-a-3-156c6  low             100
job-a-4-924cc  normal          500
```
PreemptedWorkload              Preempted workload team-a/job-a-2-7865c (UID: 2261f6bd-01bb-478e-8e13-dec3f99c726b) in ClusterQueue cq-team-a; preemptor effective priority: 1000 (base: 1000, boost: 0); preemptee effective priority: 500 (base: 500, boost: 0)
WaitingForPreemptedWorkloads   couldn't assign flavors to pod set main: insufficient unused quota for nvidia.com/gpu in flavor fake-gpu, 16 more needed. Pending the preemption of 1 workload(s)
WaitingForPreemptedWorkloads   couldn't assign flavors to pod set main: insufficient unused quota for nvidia.com/gpu in flavor fake-gpu, 16 more needed. Pending the preemption of 1 workload(s)
WaitingForPreemptedWorkloads   Workload will fit after bound Pods from released TAS reservations terminate or are deleted
EvictedDueToPreempted          Preempted to accommodate a workload (UID: 2261f6bd-01bb-478e-8e13-dec3f99c726b, JobUID: ada7895a-ee0e-4978-8170-2ecd68d2b288) due to prioritization in the ClusterQueue; preemptor path: /gpu-pool/cq-team-a; preemptee path: /gpu-pool/cq-team-a
Preempted                      Preempted to accommodate a workload (UID: 2261f6bd-01bb-478e-8e13-dec3f99c726b, JobUID: ada7895a-ee0e-4978-8170-2ecd68d2b288) due to prioritization in the ClusterQueue; preemptor path: /gpu-pool/cq-team-a; preemptee path: /gpu-pool/cq-team-a; preemptor effective priority: 500 (base: 500, boost: 0); preemptee effective priority: 100 (base: 100, boost: 0)
