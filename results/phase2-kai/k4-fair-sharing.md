## K4. 공정 분배

C는 비어 있고, A가 GPU 8짜리 짧은 Job(Pod 1개, 90초) 12개를 먼저 제출하고 30초 뒤 B가 12개를 제출한다.

10:52:00 submitted kai-a/a-9 queue=team-a replicas=1 gpu/pod=8 prio=train
10:52:00 submitted kai-a/a-12 queue=team-a replicas=1 gpu/pod=8 prio=train
10:52:00 submitted kai-a/a-4 queue=team-a replicas=1 gpu/pod=8 prio=train
10:52:00 submitted kai-a/a-3 queue=team-a replicas=1 gpu/pod=8 prio=train
10:52:00 submitted kai-a/a-10 queue=team-a replicas=1 gpu/pod=8 prio=train
10:52:01 submitted kai-a/a-7 queue=team-a replicas=1 gpu/pod=8 prio=train
10:52:01 submitted kai-a/a-1 queue=team-a replicas=1 gpu/pod=8 prio=train
10:52:01 submitted kai-a/a-8 queue=team-a replicas=1 gpu/pod=8 prio=train
10:52:01 submitted kai-a/a-6 queue=team-a replicas=1 gpu/pod=8 prio=train
10:52:01 submitted kai-a/a-2 queue=team-a replicas=1 gpu/pod=8 prio=train
10:52:01 submitted kai-a/a-5 queue=team-a replicas=1 gpu/pod=8 prio=train
10:52:01 submitted kai-a/a-11 queue=team-a replicas=1 gpu/pod=8 prio=train
10:52:34 submitted kai-b/b-6 queue=team-b replicas=1 gpu/pod=8 prio=train
10:52:34 submitted kai-b/b-11 queue=team-b replicas=1 gpu/pod=8 prio=train
10:52:34 submitted kai-b/b-10 queue=team-b replicas=1 gpu/pod=8 prio=train
10:52:34 submitted kai-b/b-12 queue=team-b replicas=1 gpu/pod=8 prio=train
10:52:34 submitted kai-b/b-7 queue=team-b replicas=1 gpu/pod=8 prio=train
10:52:34 submitted kai-b/b-8 queue=team-b replicas=1 gpu/pod=8 prio=train
10:52:34 submitted kai-b/b-9 queue=team-b replicas=1 gpu/pod=8 prio=train
10:52:34 submitted kai-b/b-5 queue=team-b replicas=1 gpu/pod=8 prio=train
10:52:34 submitted kai-b/b-4 queue=team-b replicas=1 gpu/pod=8 prio=train
10:52:34 submitted kai-b/b-2 queue=team-b replicas=1 gpu/pod=8 prio=train
10:52:34 submitted kai-b/b-3 queue=team-b replicas=1 gpu/pod=8 prio=train
10:52:34 submitted kai-b/b-1 queue=team-b replicas=1 gpu/pod=8 prio=train
### 2026-12-29T10:53:04Z B 제출 30s 후

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                40             32         64
team-b                24             16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                      QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-a-12-0fcec6c6-5b4a-42dd-b3d4-6b7019fd697f  team-a  train     1    -
kai-a      pg-a-3-59ccc726-fbad-4132-9465-6425b4b18921   team-a  train     1    -
kai-a      pg-a-4-e921b9cd-d444-4f50-ad34-6cda6d6df2fc   team-a  train     1    -
kai-a      pg-a-9-06e969c6-531a-4ac5-b9c7-4505cf88b251   team-a  train     1    -
kai-a      pg-a-1-20d40abc-38ac-41df-b49f-4457902fe736   team-a  train     1    -
kai-a      pg-a-10-52faf8e5-3e45-40cc-b264-d43a925b517c  team-a  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-a/a-10-0-kc2
kai-a      pg-a-11-0ffc3e5d-5916-4a3e-9c01-afedb66516e8  team-a  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-a/a-11-0-sjv
kai-a      pg-a-2-5bd20f99-88bf-4922-8041-d22e3e646bb3   team-a  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-a/a-2-0-qj22
kai-a      pg-a-5-316a0223-1316-4d6d-b4cf-a328d966a15b   team-a  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-a/a-5-0-vxdk
kai-a      pg-a-6-f0492adb-cdbd-4da6-b72e-9be6d0e58fcb   team-a  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-a/a-6-0-8bgs
kai-a      pg-a-7-24620f4b-a5ed-4a0e-ad21-5441547b7658   team-a  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-a/a-7-0-6sht
kai-a      pg-a-8-321d4450-cdc7-4f45-b83e-7b7ef9b2e3a5   team-a  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-a/a-8-0-rv2t
kai-b      pg-b-1-7845b392-3fe0-48bd-9b32-3ab7b36ab335   team-b  train     1    -
kai-b      pg-b-10-a37d993c-c053-483f-b549-1c8afa24a4fd  team-b  train     1    -
kai-b      pg-b-11-bb546b3b-c7a0-46be-8833-2ff2c7749faf  team-b  train     1    -
kai-b      pg-b-12-0e6b72de-ddc3-4487-96aa-d1b722b1b3d0  team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-12-0-mn4
kai-b      pg-b-2-1eaac99e-4006-4cba-bc4a-2a779ab0732a   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-2-0-kqlz
kai-b      pg-b-3-2d3afcf6-7ad5-4986-9701-4ec34912d9d8   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-3-0-6djl
kai-b      pg-b-4-0bfdaf7a-fd56-4c3b-97f5-64cbda7a93b4   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-4-0-xwdj
kai-b      pg-b-6-9e5e9672-9e49-4b80-8c86-0c4c0c25d509   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-6-0-42cs
kai-b      pg-b-7-2e29d83c-e291-4043-93c4-b08f7f5bf2f4   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-7-0-79kb
kai-b      pg-b-8-0ee2e060-0de1-4482-bec4-0f8051293c08   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-8-0-cvvt
kai-b      pg-b-9-b3067f44-5392-471d-a21f-2c09a0bb0670   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-9-0-wzct
kai-b      pg-b-5-9485d4e6-a4d0-4ea1-b005-cce6833349f7   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-5-0-7nrw

a-1: Running=1
a-10: Pending=1
a-11: Pending=1
a-12: Running=1
a-2: Pending=1
a-3: Running=1
a-4: Running=1
a-5: Pending=1
a-6: Pending=1
a-7: Pending=1
a-8: Pending=1
a-9: Running=1
b-1: Running=1
b-10: Running=1
b-11: Running=1
b-12: Pending=1
b-2: Pending=1
b-3: Pending=1
b-4: Pending=1
b-5: Pending=1
b-6: Pending=1
b-7: Pending=1
b-8: Pending=1
b-9: Pending=1

JOB         ACTIVE  FAILED_PODS  STATE
kai-a/a-1   1       0            Running/Waiting
kai-a/a-10  1       1            Running/Waiting
kai-a/a-11  1       1            Running/Waiting
kai-a/a-12  1       0            Running/Waiting
kai-a/a-2   1       1            Running/Waiting
kai-a/a-3   1       0            Running/Waiting
kai-a/a-4   1       0            Running/Waiting
kai-a/a-5   1       0            Running/Waiting
kai-a/a-6   1       0            Running/Waiting
kai-a/a-7   1       0            Running/Waiting
kai-a/a-8   1       0            Running/Waiting
kai-a/a-9   1       0            Running/Waiting
kai-b/b-1   1       0            Running/Waiting
kai-b/b-10  1       0            Running/Waiting
kai-b/b-11  1       0            Running/Waiting
kai-b/b-12  1       0            Running/Waiting
kai-b/b-2   1       0            Running/Waiting
kai-b/b-3   1       0            Running/Waiting
kai-b/b-4   1       0            Running/Waiting
kai-b/b-5   1       0            Running/Waiting
kai-b/b-6   1       0            Running/Waiting
kai-b/b-7   1       0            Running/Waiting
kai-b/b-8   1       0            Running/Waiting
kai-b/b-9   1       0            Running/Waiting
```

### 2026-12-29T10:54:35Z B 제출 120s 후

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                40             32         64
team-b                24             16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                      QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-a-12-0fcec6c6-5b4a-42dd-b3d4-6b7019fd697f  team-a  train     1    -
kai-a      pg-a-3-59ccc726-fbad-4132-9465-6425b4b18921   team-a  train     1    -
kai-a      pg-a-4-e921b9cd-d444-4f50-ad34-6cda6d6df2fc   team-a  train     1    -
kai-a      pg-a-9-06e969c6-531a-4ac5-b9c7-4505cf88b251   team-a  train     1    -
kai-a      pg-a-1-20d40abc-38ac-41df-b49f-4457902fe736   team-a  train     1    -
kai-a      pg-a-10-52faf8e5-3e45-40cc-b264-d43a925b517c  team-a  train     1    -
kai-a      pg-a-11-0ffc3e5d-5916-4a3e-9c01-afedb66516e8  team-a  train     1    -
kai-a      pg-a-2-5bd20f99-88bf-4922-8041-d22e3e646bb3   team-a  train     1    -
kai-a      pg-a-5-316a0223-1316-4d6d-b4cf-a328d966a15b   team-a  train     1    -
kai-a      pg-a-6-f0492adb-cdbd-4da6-b72e-9be6d0e58fcb   team-a  train     1    -
kai-a      pg-a-7-24620f4b-a5ed-4a0e-ad21-5441547b7658   team-a  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-a/a-7-0-6sht
kai-a      pg-a-8-321d4450-cdc7-4f45-b83e-7b7ef9b2e3a5   team-a  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-a/a-8-0-rv2t
kai-b      pg-b-1-7845b392-3fe0-48bd-9b32-3ab7b36ab335   team-b  train     1    -
kai-b      pg-b-10-a37d993c-c053-483f-b549-1c8afa24a4fd  team-b  train     1    -
kai-b      pg-b-11-bb546b3b-c7a0-46be-8833-2ff2c7749faf  team-b  train     1    -
kai-b      pg-b-12-0e6b72de-ddc3-4487-96aa-d1b722b1b3d0  team-b  train     1    -
kai-b      pg-b-2-1eaac99e-4006-4cba-bc4a-2a779ab0732a   team-b  train     1    -
kai-b      pg-b-3-2d3afcf6-7ad5-4986-9701-4ec34912d9d8   team-b  train     1    -
kai-b      pg-b-4-0bfdaf7a-fd56-4c3b-97f5-64cbda7a93b4   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-4-0-xwdj
kai-b      pg-b-6-9e5e9672-9e49-4b80-8c86-0c4c0c25d509   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-6-0-42cs
kai-b      pg-b-7-2e29d83c-e291-4043-93c4-b08f7f5bf2f4   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-7-0-79kb
kai-b      pg-b-8-0ee2e060-0de1-4482-bec4-0f8051293c08   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-8-0-cvvt
kai-b      pg-b-9-b3067f44-5392-471d-a21f-2c09a0bb0670   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-9-0-wzct
kai-b      pg-b-5-9485d4e6-a4d0-4ea1-b005-cce6833349f7   team-b  train     1    UnschedulableOnNodePool:Unschedulable:PodSchedulingErrors: Resources were not found for pod kai-b/b-5-0-7nrw

a-1: Succeeded=1
a-10: Running=1
a-11: Running=1
a-12: Succeeded=1
a-2: Running=1
a-3: Succeeded=1
a-4: Succeeded=1
a-5: Running=1
a-6: Running=1
a-7: Pending=1
a-8: Pending=1
a-9: Succeeded=1
b-1: Succeeded=1
b-10: Succeeded=1
b-11: Succeeded=1
b-12: Running=1
b-2: Running=1
b-3: Running=1
b-4: Pending=1
b-5: Pending=1
b-6: Pending=1
b-7: Pending=1
b-8: Pending=1
b-9: Pending=1

JOB         ACTIVE  FAILED_PODS  STATE
kai-a/a-1   0       0            SuccessCriteriaMet,Complete
kai-a/a-10  1       1            Running/Waiting
kai-a/a-11  1       1            Running/Waiting
kai-a/a-12  0       0            SuccessCriteriaMet,Complete
kai-a/a-2   1       1            Running/Waiting
kai-a/a-3   0       0            SuccessCriteriaMet,Complete
kai-a/a-4   0       0            SuccessCriteriaMet,Complete
kai-a/a-5   1       0            Running/Waiting
kai-a/a-6   1       0            Running/Waiting
kai-a/a-7   1       0            Running/Waiting
kai-a/a-8   1       0            Running/Waiting
kai-a/a-9   0       0            SuccessCriteriaMet,Complete
kai-b/b-1   0       0            SuccessCriteriaMet,Complete
kai-b/b-10  0       0            SuccessCriteriaMet,Complete
kai-b/b-11  0       0            SuccessCriteriaMet,Complete
kai-b/b-12  1       0            Running/Waiting
kai-b/b-2   1       0            Running/Waiting
kai-b/b-3   1       0            Running/Waiting
kai-b/b-4   1       0            Running/Waiting
kai-b/b-5   1       0            Running/Waiting
kai-b/b-6   1       0            Running/Waiting
kai-b/b-7   1       0            Running/Waiting
kai-b/b-8   1       0            Running/Waiting
kai-b/b-9   1       0            Running/Waiting
```

### 2026-12-29T10:56:37Z B 제출 240s 후

```
QUEUE                 GPU_ALLOCATED  GPU_QUOTA  GPU_LIMIT
default-parent-queue  0              0          -1
default-queue         0              0          -1
gpu-pool              64             64         -1
team-a                16             32         64
team-b                48             16         64
team-c                0              16         64

NAMESPACE  PODGROUP                                      QUEUE   PRIORITY  MIN  LAST_CONDITION
kai-a      pg-a-12-0fcec6c6-5b4a-42dd-b3d4-6b7019fd697f  team-a  train     1    -
kai-a      pg-a-3-59ccc726-fbad-4132-9465-6425b4b18921   team-a  train     1    -
kai-a      pg-a-4-e921b9cd-d444-4f50-ad34-6cda6d6df2fc   team-a  train     1    -
kai-a      pg-a-9-06e969c6-531a-4ac5-b9c7-4505cf88b251   team-a  train     1    -
kai-a      pg-a-1-20d40abc-38ac-41df-b49f-4457902fe736   team-a  train     1    -
kai-a      pg-a-10-52faf8e5-3e45-40cc-b264-d43a925b517c  team-a  train     1    -
kai-a      pg-a-11-0ffc3e5d-5916-4a3e-9c01-afedb66516e8  team-a  train     1    -
kai-a      pg-a-2-5bd20f99-88bf-4922-8041-d22e3e646bb3   team-a  train     1    -
kai-a      pg-a-5-316a0223-1316-4d6d-b4cf-a328d966a15b   team-a  train     1    -
kai-a      pg-a-6-f0492adb-cdbd-4da6-b72e-9be6d0e58fcb   team-a  train     1    -
kai-a      pg-a-7-24620f4b-a5ed-4a0e-ad21-5441547b7658   team-a  train     1    -
kai-a      pg-a-8-321d4450-cdc7-4f45-b83e-7b7ef9b2e3a5   team-a  train     1    -
kai-b      pg-b-1-7845b392-3fe0-48bd-9b32-3ab7b36ab335   team-b  train     1    -
kai-b      pg-b-10-a37d993c-c053-483f-b549-1c8afa24a4fd  team-b  train     1    -
kai-b      pg-b-11-bb546b3b-c7a0-46be-8833-2ff2c7749faf  team-b  train     1    -
kai-b      pg-b-12-0e6b72de-ddc3-4487-96aa-d1b722b1b3d0  team-b  train     1    -
kai-b      pg-b-2-1eaac99e-4006-4cba-bc4a-2a779ab0732a   team-b  train     1    -
kai-b      pg-b-3-2d3afcf6-7ad5-4986-9701-4ec34912d9d8   team-b  train     1    -
kai-b      pg-b-4-0bfdaf7a-fd56-4c3b-97f5-64cbda7a93b4   team-b  train     1    -
kai-b      pg-b-6-9e5e9672-9e49-4b80-8c86-0c4c0c25d509   team-b  train     1    -
kai-b      pg-b-7-2e29d83c-e291-4043-93c4-b08f7f5bf2f4   team-b  train     1    -
kai-b      pg-b-8-0ee2e060-0de1-4482-bec4-0f8051293c08   team-b  train     1    -
kai-b      pg-b-9-b3067f44-5392-471d-a21f-2c09a0bb0670   team-b  train     1    -
kai-b      pg-b-5-9485d4e6-a4d0-4ea1-b005-cce6833349f7   team-b  train     1    -

a-1: Succeeded=1
a-10: Succeeded=1
a-11: Succeeded=1
a-12: Succeeded=1
a-2: Succeeded=1
a-3: Succeeded=1
a-4: Succeeded=1
a-5: Succeeded=1
a-6: Succeeded=1
a-7: Running=1
a-8: Running=1
a-9: Succeeded=1
b-1: Succeeded=1
b-10: Succeeded=1
b-11: Succeeded=1
b-12: Succeeded=1
b-2: Succeeded=1
b-3: Succeeded=1
b-4: Running=1
b-5: Running=1
b-6: Running=1
b-7: Running=1
b-8: Running=1
b-9: Running=1

JOB         ACTIVE  FAILED_PODS  STATE
kai-a/a-1   0       0            SuccessCriteriaMet,Complete
kai-a/a-10  0       1            SuccessCriteriaMet,Complete
kai-a/a-11  0       1            SuccessCriteriaMet,Complete
kai-a/a-12  0       0            SuccessCriteriaMet,Complete
kai-a/a-2   0       1            SuccessCriteriaMet,Complete
kai-a/a-3   0       0            SuccessCriteriaMet,Complete
kai-a/a-4   0       0            SuccessCriteriaMet,Complete
kai-a/a-5   0       0            SuccessCriteriaMet,Complete
kai-a/a-6   0       0            SuccessCriteriaMet,Complete
kai-a/a-7   1       0            Running/Waiting
kai-a/a-8   1       0            Running/Waiting
kai-a/a-9   0       0            SuccessCriteriaMet,Complete
kai-b/b-1   0       0            SuccessCriteriaMet,Complete
kai-b/b-10  0       0            SuccessCriteriaMet,Complete
kai-b/b-11  0       0            SuccessCriteriaMet,Complete
kai-b/b-12  0       0            SuccessCriteriaMet,Complete
kai-b/b-2   0       0            SuccessCriteriaMet,Complete
kai-b/b-3   0       0            SuccessCriteriaMet,Complete
kai-b/b-4   1       0            Running/Waiting
kai-b/b-5   1       0            Running/Waiting
kai-b/b-6   1       0            Running/Waiting
kai-b/b-7   1       0            Running/Waiting
kai-b/b-8   1       0            Running/Waiting
kai-b/b-9   1       0            Running/Waiting
```

