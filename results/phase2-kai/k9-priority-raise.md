## K9. 실행 중 우선순위 올리기 (KAI Scheduler)

B, C가 자기 몫을 채우고 A가 train(50) 2개로 32를 채운다. A가 train 1개(a-3)를 더 제출하면 자리가 없어 Pending이다.
1단계: a-3의 PodGroup `spec.priorityClassName`을 build-preemptible(75)로 바꾼다. 2단계: Job에 `priorityClassName` label을 붙인다.

13:25:03 submitted kai-b/b-1 queue=team-b replicas=2 gpu/pod=8 prio=train
13:25:04 submitted kai-c/c-1 queue=team-c replicas=2 gpu/pod=8 prio=train
13:25:05 submitted kai-a/a-1 queue=team-a replicas=2 gpu/pod=8 prio=train
13:25:05 submitted kai-a/a-2 queue=team-a replicas=2 gpu/pod=8 prio=train
13:25:46 submitted kai-a/a-3 queue=team-a replicas=2 gpu/pod=8 prio=train
### 2026-12-29T13:26:16Z 변경 전: a-3 Pending

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                32             32         64
team-b                16             16         64
team-c                16             16         64

NAMESPACE  PODGROUP                                     QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-a-1-ed8622e0-1aa2-418d-8c78-e01c36f51ba8  team-a  train     2    -
kai-a      pg-a-2-319fbce0-ea8b-4323-8074-a6d04fa44291  team-a  train     2    -
kai-a      pg-a-3-985438fb-a6d1-4da2-9cd7-93acb9a9ace2  team-a  train     2    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were found for 0 pods while 2 are requi
kai-b      pg-b-1-3ca12e66-207f-4df1-be57-8115dbf4861d  team-b  train     2    -
kai-c      pg-c-1-156ae1ce-b963-4762-8c25-eeed4b3a702e  team-c  train     2    -

a-1: Running=2
a-2: Running=2
a-3: Pending=2
b-1: Running=2
c-1: Running=2

JOB        ACTIVE  FAILED_PODS  STATE
kai-a/a-1  2       0            Running/Waiting
kai-a/a-2  2       0            Running/Waiting
kai-a/a-3  2       0            Running/Waiting
kai-b/b-1  2       0            Running/Waiting
kai-c/c-1  2       0            Running/Waiting
```

1단계: kubectl patch podgroup.scheduling.run.ai/pg-a-3-985438fb-a6d1-4da2-9cd7-93acb9a9ace2 spec.priorityClassName=build-preemptible (13:26:23)
    podgroup.scheduling.run.ai/pg-a-3-985438fb-a6d1-4da2-9cd7-93acb9a9ace2 patched
15초 뒤 PodGroup priorityClassName: train
### 2026-12-29T13:27:39Z 1단계 75초 후

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                32             32         64
team-b                16             16         64
team-c                16             16         64

NAMESPACE  PODGROUP                                     QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-a-1-ed8622e0-1aa2-418d-8c78-e01c36f51ba8  team-a  train     2    -
kai-a      pg-a-2-319fbce0-ea8b-4323-8074-a6d04fa44291  team-a  train     2    -
kai-a      pg-a-3-985438fb-a6d1-4da2-9cd7-93acb9a9ace2  team-a  train     2    -
kai-b      pg-b-1-3ca12e66-207f-4df1-be57-8115dbf4861d  team-b  train     2    -
kai-c      pg-c-1-156ae1ce-b963-4762-8c25-eeed4b3a702e  team-c  train     2    -

a-1: Running=2
a-3: Running=2
b-1: Running=2
c-1: Running=2

JOB        ACTIVE  FAILED_PODS  STATE
kai-a/a-1  2       0            Running/Waiting
kai-a/a-2  0       2            FailureTarget,Failed
kai-a/a-3  2       0            Running/Waiting
kai-b/b-1  2       0            Running/Waiting
kai-c/c-1  2       0            Running/Waiting
```

2단계: kubectl label job a-3 priorityClassName=build-preemptible (13:27:47)
    job.batch/a-3 labeled
15초 뒤 PodGroup priorityClassName: train
### 2026-12-29T13:29:02Z 2단계 75초 후

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                32             32         64
team-b                16             16         64
team-c                16             16         64

NAMESPACE  PODGROUP                                     QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-a-1-ed8622e0-1aa2-418d-8c78-e01c36f51ba8  team-a  train     2    -
kai-a      pg-a-2-319fbce0-ea8b-4323-8074-a6d04fa44291  team-a  train     2    -
kai-a      pg-a-3-985438fb-a6d1-4da2-9cd7-93acb9a9ace2  team-a  train     2    -
kai-b      pg-b-1-3ca12e66-207f-4df1-be57-8115dbf4861d  team-b  train     2    -
kai-c      pg-c-1-156ae1ce-b963-4762-8c25-eeed4b3a702e  team-c  train     2    -

a-1: Running=2
a-3: Running=2
b-1: Running=2
c-1: Running=2

JOB        ACTIVE  FAILED_PODS  STATE
kai-a/a-1  2       0            Running/Waiting
kai-a/a-2  0       2            FailureTarget,Failed
kai-a/a-3  2       0            Running/Waiting
kai-b/b-1  2       0            Running/Waiting
kai-c/c-1  2       0            Running/Waiting
```

```
Evict                  pg-big-1-8b128a0f-e864-4077-a850-245bc1c2f5be   Workload doesn't meet the minimum required number of pods (8), evicting remaining pod: kai-a/big-1-7-sz7bl
Evict                  pg-big-1-8b128a0f-e864-4077-a850-245bc1c2f5be   Workload doesn't meet the minimum required number of pods (8), evicting remaining pod: kai-a/big-1-4-jlbcg
Evict                  pg-a-2-319fbce0-ea8b-4323-8074-a6d04fa44291     Pod kai-a/a-2-1-d57kf was preempted by higher priority workload kai-a/pg-a-3-985438fb-a6d1-4da2-9cd7-93acb9a9ace2
Evict                  pg-a-2-319fbce0-ea8b-4323-8074-a6d04fa44291     Pod kai-a/a-2-0-7mph4 was preempted by higher priority workload kai-a/pg-a-3-985438fb-a6d1-4da2-9cd7-93acb9a9ace2
```
