## KV3. Kueue 선점(S2)과 회수(S3)를 Volcano Pod로

12:13:03 submitted team-b/b-1 lq=lq-team-b replicas=2 gpu/pod=8 prio=normal (scheduler=volcano)
12:13:04 submitted team-c/c-1 lq=lq-team-c replicas=2 gpu/pod=8 prio=normal (scheduler=volcano)
12:13:05 submitted team-a/a-low-1 lq=lq-team-a replicas=2 gpu/pod=8 prio=low (scheduler=volcano)
12:13:06 submitted team-a/a-low-2 lq=lq-team-a replicas=2 gpu/pod=8 prio=low (scheduler=volcano)
### 2026-12-29T12:13:51Z high 제출 전

```
NAMESPACE  WORKLOAD           STATE     CONDITIONS
team-a     job-a-low-1-b7df5  Admitted  QuotaReserved=True:QuotaReserved,PodsReady=True:Started
team-a     job-a-low-2-8288c  Admitted  QuotaReserved=True:QuotaReserved,PodsReady=True:Started
team-b     job-b-1-2a92a      Admitted  QuotaReserved=True:QuotaReserved,PodsReady=True:Started
team-c     job-c-1-14e27      Admitted  PodsReady=True:Started,QuotaReserved=True:QuotaReserved

PODGROUP        PHASE    RUNNING  MIN  LAST_CONDITION                                 
team-a/a-low-1  Running  2        2    Scheduled:tasks  in  gang  are  ready  to  be  scheduled
team-a/a-low-2  Running  2        2    Scheduled:tasks  in  gang  are  ready  to  be  scheduled
team-b/b-1      Running  2        2    Scheduled:tasks  in  gang  are  ready  to  be  scheduled
team-c/c-1      Running  2        2    Scheduled:tasks  in  gang  are  ready  to  be  scheduled

team-a/a-low-1: Running=2
team-a/a-low-2: Running=2
team-b/b-1: Running=2
team-c/c-1: Running=2
```

12:13:54 submitted team-a/a-high-1 lq=lq-team-a replicas=2 gpu/pod=8 prio=high (scheduler=volcano)
### 2026-12-29T12:14:54Z high 제출 60s 후: Kueue가 low 하나를 suspend, Volcano는 선점하지 않음

```
NAMESPACE  WORKLOAD            STATE     CONDITIONS
team-a     job-a-low-1-b7df5   Admitted  QuotaReserved=True:QuotaReserved,PodsReady=True:Started
team-a     job-a-low-2-8288c   Evicted   QuotaReserved=False:WaitingForQuota,Evicted=True:Preempted,Preempted=True:InClusterQueue,PodsReady=False:WaitForStart
team-a     job-a-high-1-88bec  Admitted  QuotaReserved=True:QuotaReserved,PodsReady=True:Started
team-b     job-b-1-2a92a       Admitted  QuotaReserved=True:QuotaReserved,PodsReady=True:Started
team-c     job-c-1-14e27       Admitted  PodsReady=True:Started,QuotaReserved=True:QuotaReserved

PODGROUP         PHASE    RUNNING  MIN  LAST_CONDITION                                 
team-a/a-high-1  Running  2        2    Scheduled:tasks  in  gang  are  ready  to  be  scheduled
team-a/a-low-1   Running  2        2    Scheduled:tasks  in  gang  are  ready  to  be  scheduled
team-a/a-low-2   Inqueue  0        2    Scheduled:tasks  in  gang  are  ready  to  be  scheduled
team-b/b-1       Running  2        2    Scheduled:tasks  in  gang  are  ready  to  be  scheduled
team-c/c-1       Running  2        2    Scheduled:tasks  in  gang  are  ready  to  be  scheduled

team-a/a-high-1: Running=2
team-a/a-low-1: Running=2
team-b/b-1: Running=2
team-c/c-1: Running=2
```

