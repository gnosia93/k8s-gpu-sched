## S6. Topology-Aware Scheduling

노드 토폴로지 (node block rack):
```
ip-192-168-100-32.ap-northeast-2.compute.internal block-0 rack-0
ip-192-168-102-228.ap-northeast-2.compute.internal block-0 rack-0
ip-192-168-116-51.ap-northeast-2.compute.internal block-0 rack-1
ip-192-168-134-217.ap-northeast-2.compute.internal block-0 rack-1
ip-192-168-140-77.ap-northeast-2.compute.internal block-1 rack-2
ip-192-168-155-139.ap-northeast-2.compute.internal block-1 rack-2
ip-192-168-175-176.ap-northeast-2.compute.internal block-1 rack-3
ip-192-168-187-155.ap-northeast-2.compute.internal block-1 rack-3
```

- tas-rack-req: Pod 2 x GPU 8, required=rack (rack 하나 = 노드 2대 = 16 GPU에 맞음)
- tas-block-req: Pod 4 x GPU 8, required=block (block 하나 = 노드 4대 = 32 GPU)
- tas-rack-req-big: Pod 3 x GPU 8, required=rack (24 GPU는 rack 하나에 안 들어감 → Pending이어야 함)
- tas-rack-pref: Pod 3 x GPU 8, preferred=rack (rack 하나에 안 들어가면 가까운 곳에 나눠 배치)
  - (나중에 덧붙임) 실제 제출은 아래 로그처럼 Pod 2개(`replicas=2`)였습니다. 위 설명은 실행 당시 스크립트의 문구이고, 스크립트는 뒤에 Pod 2개 기준으로 고쳤습니다. rack을 넘는 preferred는 S6b에서 쟀습니다.

09:58:22 submitted team-a/tas-rack-req replicas=2 gpu/pod=8 prio=high
09:58:23 submitted team-b/tas-rack-req-big replicas=3 gpu/pod=8 prio=high
09:58:44 submitted team-a/tas-block-req replicas=4 gpu/pod=8 prio=normal
09:59:04 submitted team-c/tas-rack-pref replicas=2 gpu/pod=8 prio=normal
### 2026-12-29T10:00:04Z 60s 후

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     48        16            0        2
cq-team-b     0         0             1        0
cq-team-c     16        0             0        1

NAMESPACE  WORKLOAD                    PRIORITY  STATE     REASON
team-a     job-tas-rack-req-f6cdd      high      Admitted  QuotaReserved=True:QuotaReserved
team-a     job-tas-block-req-3b3ef     normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-tas-rack-req-big-175a4  high      Pending   QuotaReserved=False:TopologyPlacementFailed
team-c     job-tas-rack-pref-4f04c     normal    Admitted  QuotaReserved=True:QuotaReserved
```

Pod 배치 (pod -> node -> block/rack):
```
team-a/tas-block-req-0-b76xs  ip-192-168-140-77.ap-northeast-2.compute.internal   block-1  rack-2
team-a/tas-block-req-1-sc9lf  ip-192-168-155-139.ap-northeast-2.compute.internal  block-1  rack-2
team-a/tas-block-req-2-68cth  ip-192-168-175-176.ap-northeast-2.compute.internal  block-1  rack-3
team-a/tas-block-req-3-lb2g8  ip-192-168-187-155.ap-northeast-2.compute.internal  block-1  rack-3
team-a/tas-rack-req-0-j42wx   ip-192-168-100-32.ap-northeast-2.compute.internal   block-0  rack-0
team-a/tas-rack-req-1-rzdhz   ip-192-168-102-228.ap-northeast-2.compute.internal  block-0  rack-0
team-c/tas-rack-pref-0-zbwvd  ip-192-168-116-51.ap-northeast-2.compute.internal   block-0  rack-1
team-c/tas-rack-pref-1-z7mmp  ip-192-168-134-217.ap-northeast-2.compute.internal  block-0  rack-1
```
