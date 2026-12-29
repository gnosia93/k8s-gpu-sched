## KV4. Kueue TAS(required=rack) + Volcano

12:15:21 submitted team-a/tas-rack lq=lq-team-a replicas=2 gpu/pod=8 prio=normal (scheduler=volcano)
12:15:22 submitted team-b/tas-block lq=lq-team-b replicas=4 gpu/pod=8 prio=normal (scheduler=volcano)
### 2026-12-29T12:16:22Z 60s 후

```
NAMESPACE  WORKLOAD             STATE     CONDITIONS
team-a     job-tas-rack-42e89   Admitted  QuotaReserved=True:QuotaReserved,PodsReady=True:Started
team-b     job-tas-block-02f8b  Admitted  QuotaReserved=True:QuotaReserved,PodsReady=True:Started

PODGROUP          PHASE    RUNNING  MIN  LAST_CONDITION                                 
team-a/tas-rack   Running  2        2    Scheduled:tasks  in  gang  are  ready  to  be  scheduled
team-b/tas-block  Running  4        4    Scheduled:tasks  in  gang  are  ready  to  be  scheduled

team-a/tas-rack: Running=2
team-b/tas-block: Running=4
```

Pod 배치:
```
team-a/tas-rack-0-djw8k Running ip-192-168-100-32.ap-northeast-2.compute.internal sched=volcano nodeSelector={"kubernetes.io/hostname":"ip-192-168-100-32.ap-northeast-2.compute.internal","role":"fake-gpu"}
team-a/tas-rack-1-nv2hl Running ip-192-168-102-228.ap-northeast-2.compute.internal sched=volcano nodeSelector={"kubernetes.io/hostname":"ip-192-168-102-228.ap-northeast-2.compute.internal","role":"fake-gpu"}
team-b/tas-block-0-svxgn Running ip-192-168-140-77.ap-northeast-2.compute.internal sched=volcano nodeSelector={"kubernetes.io/hostname":"ip-192-168-140-77.ap-northeast-2.compute.internal","role":"fake-gpu"}
team-b/tas-block-1-vzvxl Running ip-192-168-155-139.ap-northeast-2.compute.internal sched=volcano nodeSelector={"kubernetes.io/hostname":"ip-192-168-155-139.ap-northeast-2.compute.internal","role":"fake-gpu"}
team-b/tas-block-2-2v4dl Running ip-192-168-175-176.ap-northeast-2.compute.internal sched=volcano nodeSelector={"kubernetes.io/hostname":"ip-192-168-175-176.ap-northeast-2.compute.internal","role":"fake-gpu"}
team-b/tas-block-3-q4mdm Running ip-192-168-187-155.ap-northeast-2.compute.internal sched=volcano nodeSelector={"kubernetes.io/hostname":"ip-192-168-187-155.ap-northeast-2.compute.internal","role":"fake-gpu"}

ip-192-168-100-32.ap-northeast-2.compute.internal block-0 rack-0
ip-192-168-102-228.ap-northeast-2.compute.internal block-0 rack-0
ip-192-168-116-51.ap-northeast-2.compute.internal block-0 rack-1
ip-192-168-134-217.ap-northeast-2.compute.internal block-0 rack-1
ip-192-168-140-77.ap-northeast-2.compute.internal block-1 rack-2
ip-192-168-155-139.ap-northeast-2.compute.internal block-1 rack-2
ip-192-168-175-176.ap-northeast-2.compute.internal block-1 rack-3
ip-192-168-187-155.ap-northeast-2.compute.internal block-1 rack-3
```
