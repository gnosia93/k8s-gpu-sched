## S8. 실행 중 노드 장애 (drain), waitForPodsReady recoveryTimeout=1m

Pod 8 x GPU 8 Job(backoffLimit 6)이 Running일 때 노드 1대를 drain한다. 대체 Pod는 놓을 자리가 없다.

11:42:06 submitted team-a/big-1 replicas=8 gpu/pod=8 prio=normal
### 2026-12-29T11:42:46Z drain 전

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     64        32            0        1
cq-team-b     0         0             0        0
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD         PRIORITY  STATE     REASON
team-a     job-big-1-6ae85  normal    Admitted  QuotaReserved=True:QuotaReserved
```

drain: ip-192-168-100-32.ap-northeast-2.compute.internal (11:42:47)
### 2026-12-29T11:43:20Z drain 30s 후: Pod 1개가 Pending이어야 함

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     0         0             1        0
cq-team-b     0         0             0        0
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD         PRIORITY  STATE    REASON
team-a     job-big-1-6ae85  normal    Evicted  QuotaReserved=False:TopologyPlacementFailed,Evicted=True:NodeFailures
```

### 2026-12-29T11:44:21Z drain 90s 후: recoveryTimeout(1m)으로 Workload 전체가 evict되고, TAS가 노드 부족으로 재admission을 막아야 함

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     0         0             1        0
cq-team-b     0         0             0        0
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD         PRIORITY  STATE    REASON
team-a     job-big-1-6ae85  normal    Evicted  QuotaReserved=False:TopologyPlacementFailed,Evicted=True:NodeFailures
```

QuotaReserved                  Quota reserved in ClusterQueue cq-team-a, wait time since queued was 0s; Flavors considered: main: fake-gpu(Fit;borrow=1)
Admitted                       Admitted by ClusterQueue cq-team-a, wait time since reservation was 0s
QuotaReserved                  Quota reserved in ClusterQueue cq-team-a, wait time since queued was 1s; Flavors considered: main: fake-gpu(Fit;borrow=1)
Admitted                       Admitted by ClusterQueue cq-team-a, wait time since reservation was 1s
QuotaReserved                  Quota reserved in ClusterQueue cq-team-a, wait time since queued was 1s; Flavors considered: main: fake-gpu(Fit;borrow=1)
Admitted                       Admitted by ClusterQueue cq-team-a, wait time since reservation was 0s
uncordon: ip-192-168-100-32.ap-northeast-2.compute.internal (11:44:22)
### 2026-12-29T11:45:22Z uncordon 60s 후: 다시 admit되어 8개 Running이어야 함

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     64        32            0        1
cq-team-b     0         0             0        0
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD         PRIORITY  STATE     REASON
team-a     job-big-1-6ae85  normal    Admitted  QuotaReserved=True:QuotaReserved,Evicted=False:QuotaReserved
```

