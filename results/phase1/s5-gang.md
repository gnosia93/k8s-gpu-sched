## S5. all-or-nothing admission과 waitForPodsReady

### S5a. S0와 같은 Job 2개 (Pod 5 x GPU 8 = 40 GPU)를 Kueue로 제출

09:54:07 submitted team-a/job-b replicas=5 gpu/pod=8 prio=normal
09:54:07 submitted team-a/job-a replicas=5 gpu/pod=8 prio=normal
### 2026-12-29T09:55:07Z 60s 후: 하나는 Admitted, 하나는 Pending이어야 함 (deadlock 없음)

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     40        8             1        1
cq-team-b     0         0             0        0
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD         PRIORITY  STATE     REASON
team-a     job-job-a-a914e  normal    Pending   QuotaReserved=False:WaitingForQuota
team-a     job-job-b-83852  normal    Admitted  QuotaReserved=True:QuotaReserved
```

    NAMESPACE  POD            PHASE    NODE
    team-a     job-b-0-49jzz  Running  ip-192-168-100-32.ap-northeast-2.compute.internal
    team-a     job-b-1-v8ks7  Running  ip-192-168-102-228.ap-northeast-2.compute.internal
    team-a     job-b-2-wxrmq  Running  ip-192-168-116-51.ap-northeast-2.compute.internal
    team-a     job-b-3-5lg2n  Running  ip-192-168-134-217.ap-northeast-2.compute.internal
    team-a     job-b-4-q75t2  Running  ip-192-168-140-77.ap-northeast-2.compute.internal

rendezvous 로그:

### S5b. 쿼터는 있지만 실제 노드가 부족한 경우 (waitForPodsReady timeout=2m)

fake-gpu 노드 1대를 cordon해서 실제 GPU는 56장만 남긴다. 쿼터(64)는 그대로다. A가 Pod 8 x GPU 8 = 64 GPU Job을 제출한다.

cordon: node/ip-192-168-100-32.ap-northeast-2.compute.internal

09:55:17 submitted team-a/big-1 replicas=8 gpu/pod=8 prio=normal
### 2026-12-29T09:56:17Z 60s 후

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     0         0             1        0
cq-team-b     0         0             0        0
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD         PRIORITY  STATE    REASON
team-a     job-big-1-b937f  normal    Pending  QuotaReserved=False:TopologyPlacementFailed
```

### 2026-12-29T09:58:18Z 180s 후: timeout(2m)이 지나서 Evicted(PodsReadyTimeout) 후 재대기해야 함

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     0         0             1        0
cq-team-b     0         0             0        0
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD         PRIORITY  STATE    REASON
team-a     job-big-1-b937f  normal    Pending  QuotaReserved=False:TopologyPlacementFailed
```

<nil>   QuotaReserved                  Quota reserved in ClusterQueue cq-team-a, wait time since queued was 5s
<nil>   Admitted                       Admitted by ClusterQueue cq-team-a, wait time since reservation was 0s
<nil>   TopologyPlacementFailed        couldn't assign flavors to pod set main: topology "fake-gpu-topology" allows to fit only 7 out of 8 pod(s)
<nil>   TopologyPlacementFailed        couldn't assign flavors to pod set main: topology "fake-gpu-topology" allows to fit only 7 out of 8 pod(s)
<nil>   WaitingForQuota                couldn't assign flavors to pod set main: insufficient unused quota for nvidia.com/gpu in flavor fake-gpu, 16 more needed
<nil>   WaitingForQuota                couldn't assign flavors to pod set main: insufficient unused quota for nvidia.com/gpu in flavor fake-gpu, 16 more needed
<nil>   QuotaReserved                  Quota reserved in ClusterQueue cq-team-a, wait time since queued was 1s; Flavors considered: main: fake-gpu(Fit;borrow=1)
<nil>   Admitted                       Admitted by ClusterQueue cq-team-a, wait time since reservation was 1s
uncordon: node/ip-192-168-100-32.ap-northeast-2.compute.internal
