## S10b. PreemptionLimit: 300초에 선점 1회

S10a 설정에 [PreemptionLimit](../../manifests/kueue-alpha/preemption-limit.yaml)(Global, limit 1, windowSeconds 300)를 추가한다.
A가 low 2개로 쿼터를 채우고 130초 기다린 뒤(둘 다 선점 후보) high 2개를 동시에 제출한다. 처음에는 1개만 선점되어야 한다.

11:58:07 submitted team-b/b-1 replicas=2 gpu/pod=8 prio=normal
11:58:07 submitted team-c/c-1 replicas=2 gpu/pod=8 prio=normal
11:58:08 submitted team-a/a-low-1 replicas=2 gpu/pod=8 prio=low
11:58:09 submitted team-a/a-low-2 replicas=2 gpu/pod=8 prio=low
12:00:20 submitted team-a/a-high-1 replicas=2 gpu/pod=8 prio=high
12:00:20 submitted team-a/a-high-2 replicas=2 gpu/pod=8 prio=high
### 2026-12-29T12:01:20Z high 2개 제출 60s 후: 선점 1회만

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     32        0             2        2
cq-team-b     16        0             0        1
cq-team-c     16        0             0        1

NAMESPACE  WORKLOAD            PRIORITY  STATE     REASON
team-a     job-a-low-1-10ad9   low       Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-low-2-79801   low       Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:ConfigurablePreemption
team-a     job-a-high-1-94e35  high      Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-high-2-a489f  high      Pending   QuotaReserved=False:WaitingForQuota
team-b     job-b-1-2b2cc       normal    Admitted  QuotaReserved=True:QuotaReserved
team-c     job-c-1-d1ca2       normal    Admitted  QuotaReserved=True:QuotaReserved
```

{"window":{"lastUpdateTime":"2026-12-29T12:01:06Z","topAggregatedCounts":[{"key":"Global","value":1}]}}

### 2026-12-29T12:05:51Z high 2개 제출 330s 후: window가 지나 두 번째 선점

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     32        0             2        2
cq-team-b     16        0             0        1
cq-team-c     16        0             0        1

NAMESPACE  WORKLOAD            PRIORITY  STATE     REASON
team-a     job-a-low-1-10ad9   low       Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:ConfigurablePreemption
team-a     job-a-low-2-79801   low       Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:ConfigurablePreemption
team-a     job-a-high-1-94e35  high      Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-high-2-a489f  high      Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-1-2b2cc       normal    Admitted  QuotaReserved=True:QuotaReserved
team-c     job-c-1-d1ca2       normal    Admitted  QuotaReserved=True:QuotaReserved
```

```
<nil>   WaitingForPreemptedWorkloads   job-a-high-2-a489f   couldn't assign flavors to pod set main: insufficient unused quota for nvidia.com/gpu in flavor fake-gpu, 16 more needed. Pending the preemption of 1 workload(s)
<nil>   WaitingForPreemptedWorkloads   job-a-high-2-a489f   Workload will fit after bound Pods from released TAS reservations terminate or are deleted
<nil>   EvictedDueToPreempted          job-a-low-1-10ad9    Preempted by team-a/job-a-high-2-a489f because of preemption config min-exec-120s rule preempt-only-after-min-exec-time/0
<nil>   Preempted                      job-a-low-1-10ad9    Preempted by team-a/job-a-high-2-a489f because of preemption config min-exec-120s rule preempt-only-after-min-exec-time/0; preemptor effective priority: 1000 (base: 1000, boost: 0); preemptee effectiv
<nil>   EvictedDueToPreempted          job-a-low-2-79801    Preempted by team-a/job-a-high-1-94e35 because of preemption config min-exec-120s rule preempt-only-after-min-exec-time/0
<nil>   Preempted                      job-a-low-2-79801    Preempted by team-a/job-a-high-1-94e35 because of preemption config min-exec-120s rule preempt-only-after-min-exec-time/0; preemptor effective priority: 1000 (base: 1000, boost: 0); preemptee effectiv
<nil>   EvictedDueToPreempted          job-a-new-bf14f      Preempted by team-a/job-a-high-2-a1df5 because of preemption config min-exec-120s rule preempt-only-after-min-exec-time/0
<nil>   Preempted                      job-a-new-bf14f      Preempted by team-a/job-a-high-2-a1df5 because of preemption config min-exec-120s rule preempt-only-after-min-exec-time/0; preemptor effective priority: 1000 (base: 1000, boost: 0); preemptee effectiv
<nil>   EvictedDueToPreempted          job-a-old-6d2a5      Preempted by team-a/job-a-high-1-3eb2e because of preemption config min-exec-120s rule preempt-only-after-min-exec-time/0
<nil>   Preempted                      job-a-old-6d2a5      Preempted by team-a/job-a-high-1-3eb2e because of preemption config min-exec-120s rule preempt-only-after-min-exec-time/0; preemptor effective priority: 1000 (base: 1000, boost: 0); preemptee effectiv
```
