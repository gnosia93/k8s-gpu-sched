### S5c. TAS가 없는 flavor에서 waitForPodsReady (timeout=2m)

S5b에서는 TAS가 실제 노드 용량을 보고 admission을 막아서 waitForPodsReady까지 가지 않았다.
TAS가 없는 flavor(fake-gpu-notas)와 cohort 밖 ClusterQueue(cq-notas, GPU 64)로 같은 상황을 만든다.

cordon: node/ip-192-168-100-32.ap-northeast-2.compute.internal (실제 GPU 56, 쿼터 64)

10:01:42 submitted team-x/big-1 replicas=8 gpu/pod=8
### 2026-12-29T10:02:42Z 60s 후: Admitted, Pod 7개 Running + 1개 Pending이어야 함

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-notas      64        0             0        1
cq-team-a     0         0             0        0
cq-team-b     0         0             0        0
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD         PRIORITY  STATE     REASON
team-x     job-big-1-ef172  normal    Admitted  QuotaReserved=True:QuotaReserved
```

```
team-x/big-1-0-xvd8t  Running  ip-192-168-187-155.ap-northeast-2.compute.internal  block-1  rack-3
team-x/big-1-1-jqvdq  Running  ip-192-168-102-228.ap-northeast-2.compute.internal  block-0  rack-0
team-x/big-1-2-jvp4d  Running  ip-192-168-134-217.ap-northeast-2.compute.internal  block-0  rack-1
team-x/big-1-3-nh6x7  Running  ip-192-168-116-51.ap-northeast-2.compute.internal   block-0  rack-1
team-x/big-1-4-rq7b2  Running  ip-192-168-175-176.ap-northeast-2.compute.internal  block-1  rack-3
team-x/big-1-5-x4pcz  Running  ip-192-168-155-139.ap-northeast-2.compute.internal  block-1  rack-2
team-x/big-1-6-zn4rj  Running  ip-192-168-140-77.ap-northeast-2.compute.internal   block-1  rack-2
team-x/big-1-7-6z6ln  Pending  -                                                   -        -
```
### 2026-12-29T10:04:23Z 160s 후: timeout(2m) 후 Evicted(PodsReadyTimeout), Pod 삭제, 재대기해야 함

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-notas      64        0             0        1
cq-team-a     0         0             0        0
cq-team-b     0         0             0        0
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD         PRIORITY  STATE     REASON
team-x     job-big-1-ef172  normal    Admitted  QuotaReserved=True:QuotaReserved,Evicted=False:QuotaReserved
```

```
team-x/big-1-0-4xzk5  Running  ip-192-168-187-155.ap-northeast-2.compute.internal  block-1  rack-3
team-x/big-1-1-wwcc8  Running  ip-192-168-134-217.ap-northeast-2.compute.internal  block-0  rack-1
team-x/big-1-2-68t9h  Running  ip-192-168-102-228.ap-northeast-2.compute.internal  block-0  rack-0
team-x/big-1-3-lpsjr  Running  ip-192-168-116-51.ap-northeast-2.compute.internal   block-0  rack-1
team-x/big-1-4-vr5fx  Running  ip-192-168-175-176.ap-northeast-2.compute.internal  block-1  rack-3
team-x/big-1-5-8p4hg  Running  ip-192-168-155-139.ap-northeast-2.compute.internal  block-1  rack-2
team-x/big-1-6-hkrvx  Running  ip-192-168-140-77.ap-northeast-2.compute.internal   block-1  rack-2
team-x/big-1-7-4tpm5  Pending  -                                                   -        -
```

Workload 이벤트:
```
REASON                         MSG
QuotaReserved                  Quota reserved in ClusterQueue cq-notas, wait time since queued was 1s
Admitted                       Admitted by ClusterQueue cq-notas, wait time since reservation was 1s
EvictedDueToPodsReadyTimeout   Exceeded the PodsReady timeout team-x/job-big-1-ef172
QuotaReserved                  Quota reserved in ClusterQueue cq-notas, wait time since queued was 0s
Admitted                       Admitted by ClusterQueue cq-notas, wait time since reservation was 0s
```
requeueState: count=1 requeueAt=-
uncordon: node/ip-192-168-100-32.ap-northeast-2.compute.internal
