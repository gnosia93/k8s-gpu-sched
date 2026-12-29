## S6b. TAS preferred=rack, rack 하나(16 GPU)를 넘는 Job

- tas-pref-3: Pod 3 x GPU 8 = 24 GPU, preferred=rack. rack 하나에 안 들어가므로 같은 block 안의 rack 2개에 나눠야 함
- tas-pref-5: Pod 5 x GPU 8 = 40 GPU, preferred=rack. block 하나(32 GPU)도 넘으므로 block 2개에 걸쳐야 함 (남은 GPU 40)

10:04:45 submitted team-a/tas-pref-3 replicas=3 gpu/pod=8 prio=normal
10:05:05 submitted team-b/tas-pref-5 replicas=5 gpu/pod=8 prio=normal
### 2026-12-29T10:06:05Z 60s 후

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-team-a     24        0             0        1
cq-team-b     40        24            0        1
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD              PRIORITY  STATE     REASON
team-a     job-tas-pref-3-b4409  normal    Admitted  QuotaReserved=True:QuotaReserved
team-b     job-tas-pref-5-3eafc  normal    Admitted  QuotaReserved=True:QuotaReserved
```

```
team-a/tas-pref-3-0-82cpd  Running  ip-192-168-100-32.ap-northeast-2.compute.internal   block-0  rack-0
team-a/tas-pref-3-1-h2fhn  Running  ip-192-168-102-228.ap-northeast-2.compute.internal  block-0  rack-0
team-a/tas-pref-3-2-96qwq  Running  ip-192-168-116-51.ap-northeast-2.compute.internal   block-0  rack-1
team-b/tas-pref-5-0-sw89d  Running  ip-192-168-134-217.ap-northeast-2.compute.internal  block-0  rack-1
team-b/tas-pref-5-1-bvbpf  Running  ip-192-168-140-77.ap-northeast-2.compute.internal   block-1  rack-2
team-b/tas-pref-5-2-scg6c  Running  ip-192-168-155-139.ap-northeast-2.compute.internal  block-1  rack-2
team-b/tas-pref-5-3-9zsvq  Running  ip-192-168-175-176.ap-northeast-2.compute.internal  block-1  rack-3
team-b/tas-pref-5-4-ptd8x  Running  ip-192-168-187-155.ap-northeast-2.compute.internal  block-1  rack-3
```
