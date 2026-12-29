## K11. 마감 시각 기반 우선순위 올리기 controller (KAI Scheduler)

PodGroup 변경은 pod-grouper가 되돌리므로(K9), controller는 **아직 Pod가 bind되지 않은 Job만** delete → create로 다시 만든다.
B, C가 자기 몫을 채우고 A가 train(50) 2개로 32를 채운다. A가 train Job 2개를 더 제출한다(자리가 없어 Pending).
- a-urgent: deadline = 지금 + 5분 → build(100)로 다시 만들어져 a-1 또는 a-2를 선점해야 함
- a-later: deadline = 지금 + 5일 → 그대로
- a-1(이미 실행 중): deadline = 지금 + 5분 → 실행 중이라 다시 만들지 않아야 함

16:46:34 submitted kai-b/b-1 queue=team-b replicas=2 gpu/pod=8 prio=train
16:46:34 submitted kai-c/c-1 queue=team-c replicas=2 gpu/pod=8 prio=train
16:46:35 submitted kai-a/a-1 queue=team-a replicas=2 gpu/pod=8 prio=train
16:46:36 submitted kai-a/a-2 queue=team-a replicas=2 gpu/pod=8 prio=train
16:47:17 submitted kai-a/a-urgent queue=team-a replicas=2 gpu/pod=8 prio=train
16:47:17 submitted kai-a/a-later queue=team-a replicas=2 gpu/pod=8 prio=train
### 2026-12-29T16:47:48Z controller 실행 전

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                32             32         64
team-b                16             16         64
team-c                16             16         64

NAMESPACE  PODGROUP                                          QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-a-1-bc15bf99-9cce-49b3-8077-bf04ed42e864       team-a  train     2    -
kai-a      pg-a-2-dc8d0563-8b27-46b0-9b0f-3a1d63d40a04       team-a  train     2    -
kai-a      pg-a-later-1c2ed449-7653-4953-9c0b-9f30c4e8387f   team-a  train     2    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were found for 0 pods while 2 are requi
kai-a      pg-a-urgent-8140a985-6be0-4088-8ecb-1031018bfcf0  team-a  train     2    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were found for 0 pods while 2 are requi
kai-b      pg-b-1-345a4ec7-a2c1-4c38-a255-c6855b922c96       team-b  train     2    -
kai-c      pg-c-1-2d439f92-4ea4-4027-9774-d7fa9f7b2f27       team-c  train     2    -

a-1: Running=2
a-2: Running=2
a-later: Pending=2
a-urgent: Pending=2
b-1: Running=2
c-1: Running=2

JOB             ACTIVE  FAILED_PODS  STATE
kai-a/a-1       2       0            Running/Waiting
kai-a/a-2       2       0            Running/Waiting
kai-a/a-later   2       0            Running/Waiting
kai-a/a-urgent  2       0            Running/Waiting
kai-b/b-1       2       0            Running/Waiting
kai-c/c-1       2       0            Running/Waiting
```

```
16:47:52 kai-a/a-1: Pod 2개가 이미 실행 중이라 다시 만들지 않음(진행 상황을 잃으므로)
16:47:53 kai-a/a-urgent: 남은 시간 267s, 우선순위 train → build (kai)
```
### 2026-12-29T16:49:08Z controller 실행 75초 후: a-urgent가 build로 Running, a-later는 Pending, a-1은 그대로여야 함

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                32             32         64
team-b                16             16         64
team-c                16             16         64

NAMESPACE  PODGROUP                                          QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-a-1-bc15bf99-9cce-49b3-8077-bf04ed42e864       team-a  train     2    -
kai-a      pg-a-2-dc8d0563-8b27-46b0-9b0f-3a1d63d40a04       team-a  train     2    -
kai-a      pg-a-later-1c2ed449-7653-4953-9c0b-9f30c4e8387f   team-a  train     2    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were found for 0 pods while 2 are requi
kai-a      pg-a-urgent-7f68dab1-0891-49b7-8a69-6df305b9f253  team-a  build     2    -
kai-b      pg-b-1-345a4ec7-a2c1-4c38-a255-c6855b922c96       team-b  train     2    -
kai-c      pg-c-1-2d439f92-4ea4-4027-9774-d7fa9f7b2f27       team-c  train     2    -

a-1: Running=2
a-later: Pending=2
a-urgent: Running=2
b-1: Running=2
c-1: Running=2

JOB             ACTIVE  FAILED_PODS  STATE
kai-a/a-1       2       0            Running/Waiting
kai-a/a-2       0       2            FailureTarget,Failed
kai-a/a-later   2       0            Running/Waiting
kai-a/a-urgent  2       0            Running/Waiting
kai-b/b-1       2       0            Running/Waiting
kai-c/c-1       2       0            Running/Waiting
```

```
JOB        PRIORITY   RECREATED
a-1        train      <none>
a-2        train      <none>
a-later    train      <none>
a-urgent   build      <none>

Evict                  pg-a-2-dc8d0563-8b27-46b0-9b0f-3a1d63d40a04        Pod kai-a/a-2-0-92g7c was preempted by higher priority workload kai-a/pg-a-urgent-7f68dab1-0891-49b7-8a69-6df305b9f253
Evict                  pg-a-2-dc8d0563-8b27-46b0-9b0f-3a1d63d40a04        Pod kai-a/a-2-1-mmkt6 was preempted by higher priority workload kai-a/pg-a-urgent-7f68dab1-0891-49b7-8a69-6df305b9f253
```
