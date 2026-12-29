## S10. alpha PreemptionConfig / PreemptionLimit (Kueue v0.21.2)

feature gate `ConfigurablePreemptions`, `ConfigurablePreemptionLimits`를 켜고 cq-team-a에 [PreemptionConfig](../../manifests/kueue-alpha/preemption-config.yaml)를 연결한다.
classical 팀 내 선점(`withinClusterQueue`)은 Never로 끄고, **실행 시간 120초 이상인 낮은 우선순위 Workload만** 선점 후보가 되게 한다.

### S10a. 최소 실행 시간 보장

B, C가 자기 쿼터를 채운다. A가 low Job a-old를 먼저 실행하고 150초 뒤 low Job a-new를 실행해 쿼터 32를 채운다.
high Job을 제출하면 classical 선점은 보통 **가장 최근에 시작한** a-new를 고르지만, 이 설정에서는 120초가 안 된 a-new는 보호되고 a-old가 선점되어야 한다.

11:52:27 submitted team-b/b-1 replicas=2 gpu/pod=8 prio=normal
11:52:27 submitted team-c/c-1 replicas=2 gpu/pod=8 prio=normal
11:52:28 submitted team-a/a-old replicas=2 gpu/pod=8 prio=low
11:54:59 submitted team-a/a-new replicas=2 gpu/pod=8 prio=low
### 2026-12-29T11:55:14Z high 제출 전 (a-old 약 165초, a-new 약 15초 실행)

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     32        0             0        2
cq-team-b     16        0             0        1
cq-team-c     16        0             0        1

NAMESPACE  WORKLOAD         PRIORITY  STATE     REASON
team-a     job-a-old-6d2a5  low       Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-new-bf14f  low       Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-1-8ab05    normal    Admitted  QuotaReserved=True:QuotaReserved
team-c     job-c-1-9aad2    normal    Admitted  QuotaReserved=True:QuotaReserved
```

11:55:15 submitted team-a/a-high-1 replicas=2 gpu/pod=8 prio=high
### 2026-12-29T11:55:55Z a-high-1 제출 40s 후: a-old가 선점되어야 함

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     32        0             1        2
cq-team-b     16        0             0        1
cq-team-c     16        0             0        1

NAMESPACE  WORKLOAD            PRIORITY  STATE     REASON
team-a     job-a-old-6d2a5     low       Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:ConfigurablePreemption
team-a     job-a-new-bf14f     low       Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-high-1-3eb2e  high      Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-1-8ab05       normal    Admitted  QuotaReserved=True:QuotaReserved
team-c     job-c-1-9aad2       normal    Admitted  QuotaReserved=True:QuotaReserved
```

11:55:56 submitted team-a/a-high-2 replicas=2 gpu/pod=8 prio=high
### 2026-12-29T11:56:26Z a-high-2 제출 30s 후: a-new는 아직 120초 미만이라 a-high-2는 Pending이어야 함

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     32        0             2        2
cq-team-b     16        0             0        1
cq-team-c     16        0             0        1

NAMESPACE  WORKLOAD            PRIORITY  STATE     REASON
team-a     job-a-old-6d2a5     low       Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:ConfigurablePreemption
team-a     job-a-new-bf14f     low       Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-high-1-3eb2e  high      Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-high-2-a1df5  high      Pending   QuotaReserved=False:WaitingForQuota
team-b     job-b-1-8ab05       normal    Admitted  QuotaReserved=True:QuotaReserved
team-c     job-c-1-9aad2       normal    Admitted  QuotaReserved=True:QuotaReserved
```

### 2026-12-29T11:57:57Z a-high-2 제출 120s 후: a-new가 120초를 넘겨 선점되어야 함

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     32        0             2        2
cq-team-b     16        0             0        1
cq-team-c     16        0             0        1

NAMESPACE  WORKLOAD            PRIORITY  STATE     REASON
team-a     job-a-old-6d2a5     low       Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:ConfigurablePreemption
team-a     job-a-new-bf14f     low       Evicted   QuotaReserved=False:PendingEvaluation,Evicted=True:Preempted,Preempted=True:ConfigurablePreemption
team-a     job-a-high-1-3eb2e  high      Admitted  QuotaReserved=True:QuotaReserved
team-a     job-a-high-2-a1df5  high      Admitted  QuotaReserved=True:QuotaReserved
team-b     job-b-1-8ab05       normal    Admitted  QuotaReserved=True:QuotaReserved
team-c     job-c-1-9aad2       normal    Admitted  QuotaReserved=True:QuotaReserved
```

```
<nil>   WaitingForPreemptedWorkloads   job-a-high-1-3eb2e   couldn't assign flavors to pod set main: insufficient unused quota for nvidia.com/gpu in flavor fake-gpu, 16 more needed. Pending the preemption of 1 workload(s)
<nil>   WaitingForPreemptedWorkloads   job-a-high-1-3eb2e   Workload will fit after bound Pods from released TAS reservations terminate or are deleted
<nil>   PreemptedWorkload              job-a-high-2-a1df5   Preempted workload team-a/job-a-new-bf14f (UID: a75c6e3b-6346-495f-883b-cbc63abecbdc) in ClusterQueue cq-team-a; preemptor effective priority: 1000 (base: 1000, boost: 0); preemptee effective priority
<nil>   WaitingForPreemptedWorkloads   job-a-high-2-a1df5   couldn't assign flavors to pod set main: insufficient unused quota for nvidia.com/gpu in flavor fake-gpu, 16 more needed. Pending the preemption of 1 workload(s)
<nil>   WaitingForPreemptedWorkloads   job-a-high-2-a1df5   couldn't assign flavors to pod set main: insufficient unused quota for nvidia.com/gpu in flavor fake-gpu, 16 more needed. Pending the preemption of 1 workload(s)
<nil>   WaitingForPreemptedWorkloads   job-a-high-2-a1df5   Workload will fit after bound Pods from released TAS reservations terminate or are deleted
<nil>   EvictedDueToPreempted          job-a-new-bf14f      Preempted by team-a/job-a-high-2-a1df5 because of preemption config min-exec-120s rule preempt-only-after-min-exec-time/0
<nil>   Preempted                      job-a-new-bf14f      Preempted by team-a/job-a-high-2-a1df5 because of preemption config min-exec-120s rule preempt-only-after-min-exec-time/0; preemptor effective priority: 1000 (base: 1000, boost: 0); preemptee effectiv
<nil>   EvictedDueToPreempted          job-a-old-6d2a5      Preempted by team-a/job-a-high-1-3eb2e because of preemption config min-exec-120s rule preempt-only-after-min-exec-time/0
<nil>   Preempted                      job-a-old-6d2a5      Preempted by team-a/job-a-high-1-3eb2e because of preemption config min-exec-120s rule preempt-only-after-min-exec-time/0; preemptor effective priority: 1000 (base: 1000, boost: 0); preemptee effectiv
```
