# KAI Scheduler 아키텍처

[← README](../README.md) · [스케줄러별 아키텍처 비교](architecture.md)

[KAI Scheduler](https://github.com/kai-scheduler/KAI-Scheduler/tree/v0.22.0)는 NVIDIA가 공개한 Kubernetes 스케줄러입니다. kube-scheduler를 대신해 **PodGroup(gang) 단위로 노드를 고르고**, 계층 Queue의 quota·fair share로 GPU(Graphics Processing Unit)를 나눕니다. 이 문서는 이 저장소에 설치한 v0.22.0을 기준으로 구성 요소, CRD(Custom Resource Definition), 스케줄링 사이클, quota·선점 계산 방식, 테스트에서 본 동작을 정리합니다. 개요 그림은 [architecture.md의 4. KAI Scheduler](architecture.md#4-kai-scheduler)에 있습니다.

> [!NOTE]
> **확인 기준**: 이름과 동작은 GitHub 저장소의 `v0.22.0` tag(`docs/`, `pkg/scheduler/actions`, `pkg/scheduler/plugins`, `deployments/kai-scheduler/crds`)에서 확인했습니다. 이 저장소에서 테스트하지 않은 내용은 "(공식 문서 기준, 이 저장소에서 미검증)"으로 표시합니다.

## 1. 구성 요소

KAI는 Helm chart가 **kai-operator**만 설치하고, operator가 `Config` CR(Custom Resource)과 `SchedulingShard` CR을 보고 나머지 구성 요소를 배포합니다([Operator 문서](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/operator/README.md)). `Config` CR은 chart의 post-install hook job이 만듭니다.

| 구성 요소 | 하는 일 | 근거 |
|---|---|---|
| kai-operator | `Config`(이 저장소는 `kai-config`), `SchedulingShard`를 reconcile해서 아래 Deployment·Service·webhook 설정을 만듭니다 | [Operator](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/operator/README.md) |
| scheduler (`kai-scheduler-<shard 이름>`, 기본 `kai-scheduler-default`) | 주기마다 snapshot을 찍고 action·plugin으로 배치를 정합니다. 결과는 BindRequest 생성과 Pod eviction입니다. `SchedulingShard`마다 Deployment가 하나씩 생깁니다 | [Scheduling Shards](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/operator/scheduling-shards.md) |
| binder | BindRequest를 watch해서 실제 bind(`pods/binding`)를 합니다. volume, DRA(Dynamic Resource Allocation) claim, GPU 공유 준비를 bind 전에 처리합니다 | [Binder](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/developer/binder.md) |
| pod-grouper | `schedulerName: kai-scheduler` Pod의 최상위 owner(Job, Deployment, JobSet 등)를 찾아 PodGroup을 만들고 계속 맞춰 둡니다 | [Pod Grouper](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/developer/pod-grouper.md) |
| podgroup-controller | PodGroup status를 갱신합니다 | [Operator](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/operator/README.md) (operand 이름만 확인, 세부 동작은 확인 못 함) |
| queue-controller | Queue status(`allocated`, `requested`, `allocatedNonPreemptible` 등)를 집계합니다 | Queue CRD의 `status` 필드 |
| admission (webhook) | Pod mutate·validate(GPU 공유 annotation 검증 등), Queue·Topology validate | `pkg/admission/webhook/{podhooks,gpusharing,queuehooks,topologyhooks}` |
| node-scale-adjuster | GPU 공유 Pod가 unschedulable일 때 GPU 전체를 요청하는 임시 Pod를 띄워 cluster autoscaler가 노드를 늘리게 합니다. 기본 꺼짐(`global.clusterAutoscaling`) (공식 문서 기준, 이 저장소에서 미검증) | [Cluster Autoscaling](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/gpu-sharing/autoscaling/README.md) |
| GPU reservation Pod | fractional GPU를 쓸 때 binder가 `kai-resource-reservation` namespace에 띄우는 Pod입니다 | [GPU Sharing](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/gpu-sharing/README.md), [G3b](test-scenarios.md#g3b) |

이 밖에 operator operand로 `numa_placement_exporter`, `prometheus`, `gpu_sharing`(gpu-fractioning 연동)이 있습니다(`pkg/operator/operands/`). 이 저장소에서는 쓰지 않았습니다.

> [!NOTE]
> **SchedulingShard**: 클러스터를 node label(`kai.scheduler/node-pool=<값>`)로 나누고 나눈 부분마다 scheduler를 하나씩 띄우는 CR입니다. shard끼리는 Queue·quota·선점이 완전히 따로 동작합니다. 이 저장소는 기본 shard `default` 하나만 씁니다.

## 2. API 객체(CRD)

| CRD | API group/version | 범위 | 역할 | 누가 만드나 |
|---|---|---|---|---|
| [Queue](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/queues/README.md) | `scheduling.run.ai/v2` | cluster | 계층 Queue. 자원별 `quota`·`limit`·`overQuotaWeight`, Queue `priority`, `preemptMinRuntime`·`reclaimMinRuntime`·`consolidationMinRuntime` | 관리자 |
| PodGroup | `scheduling.run.ai/v2alpha2` | namespace | gang 단위. `minMember`(또는 `minSubGroup`), `queue`, `priorityClassName`, `preemptibility`, `topologyConstraint`, `stalenessGracePeriod`, `preemptionDelay` | pod-grouper(직접 만들 수도 있음) |
| BindRequest | `scheduling.run.ai/v1alpha2` | namespace | scheduler → binder 전달. `podName`, `selectedNode`, `receivedResourceType`, `selectedGPUGroups`, `backoffLimit` 등. status는 `phase`, `failedAttempts` | scheduler |
| Config | `kai.scheduler/v1` | cluster | 설치 전체 설정. `spec.<구성 요소>`마다 replica, resources, plugins | Helm hook(→ operator가 읽음) |
| SchedulingShard | `kai.scheduler/v1` | cluster | shard별 scheduler 설정. `placementStrategy`, `plugins`, `actions`, `queueDepthPerAction`, `minRuntime`, `args` | 관리자(기본 `default`) |
| [Topology](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/topology/README.md) | `kai.scheduler/v1alpha1` | cluster | 노드 label 계층(예: block → rack → hostname). Job은 annotation `kai.scheduler/topology`, `kai.scheduler/topology-required-placement`, `kai.scheduler/topology-preferred-placement`로 참조 | 관리자 |

```mermaid
flowchart LR
  CFG["Config<br/>(kai-config)"] -->|operator가 배포| COMP["scheduler · binder<br/>pod-grouper · controller"]
  SS["SchedulingShard<br/>(default)"] -->|shard마다| SCH["scheduler Deployment"]
  JOB["batch/v1 Job"] -->|owner| POD["Pod"]
  POD -->|"annotation<br/>pod-group-name"| PG["PodGroup"]
  PG -->|spec.queue| Q["Queue (leaf)"]
  Q -->|parentQueue| QP["Queue (parent)"]
  PG -.->|topologyConstraint| TOPO["Topology"]
  SCH -->|만듦| BR["BindRequest"]
  BR -->|podName| POD
```

### batch/v1 Job이 PodGroup이 되는 과정

이 저장소는 Volcano Job 같은 전용 객체 없이 **일반 batch/v1 Job**을 씁니다([scripts/phase2-kai.sh](../scripts/phase2-kai.sh)의 `submit`).

```yaml
metadata:
  labels: {kai.scheduler/queue: team-a}
  annotations: {kai.scheduler/batch-min-member: "2"}   # = Pod 수
spec:
  template:
    metadata:
      labels: {kai.scheduler/queue: team-a}
    spec:
      schedulerName: kai-scheduler
      priorityClassName: train
```

1. Job controller가 Pod를 만듭니다. Pod는 `schedulerName: kai-scheduler`이므로 kube-scheduler는 무시합니다.
2. pod-grouper가 Pod의 owner를 따라 올라가 최상위 owner(Job)를 찾고, Job용 plugin으로 PodGroup `pg-<job 이름>-<job uid>`를 만듭니다([K3 로그](../results/phase2-kai/k3-borrow-reclaim.md)의 `pg-a-1-d46c9f34-...`).
3. batch/v1 Job의 `minMember` 기본값은 **1**입니다(일반 Job은 보통 gang이 필요 없다고 보기 때문). `kai.scheduler/batch-min-member` annotation이 이 값을 덮어씁니다([Batch 문서](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/batch/README.md)). 이 annotation이 없으면 Pod가 하나씩 따로 배치되어 gang이 걸리지 않습니다.
4. `queue`는 label `kai.scheduler/queue`에서, `priorityClassName`은 Pod `spec.priorityClassName` 또는 `priorityClassName` label에서 가져옵니다. 없으면 Job은 `train`이 기본값입니다([Priority 문서](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/priority/README.md)).
5. pod-grouper는 Pod에 `pod-group-name` annotation을 붙여 PodGroup과 연결합니다.

> [!NOTE]
> **pod-grouper가 PodGroup의 주인입니다.** pod-grouper는 PodGroup을 만들기만 하는 것이 아니라 owner를 기준으로 계속 맞춰 둡니다(공식 문서 그림의 "Create PodGroup if needed / Update PodGroup"). 그래서 PodGroup `spec.priorityClassName`을 직접 바꿔도 15초 안에 되돌아갔습니다([K9](test-scenarios.md#k9)). PodGroup을 직접 관리하려면 owner chain에 `kai.scheduler/skip-podgrouper: "true"`를 달고 PodGroup과 `pod-group-name` annotation을 직접 만들어야 합니다(공식 문서 기준, 이 저장소에서 미검증).

## 3. Job 하나가 실행되기까지

```mermaid
sequenceDiagram
  participant U as 사용자
  participant API as kube-apiserver
  participant JC as Job controller
  participant PGR as pod-grouper
  participant S as scheduler
  participant B as binder
  participant K as kubelet
  U->>API: Job 생성 (label queue, annotation batch-min-member)
  API->>JC: watch Job
  JC->>API: Pod N개 생성 (admission webhook 통과)
  API->>PGR: watch Pod
  PGR->>API: PodGroup 생성, Pod에 pod-group-name
  loop 스케줄링 사이클
    S->>S: cache 동기화 → snapshot → session
    S->>S: actions (allocate → … → stalegangeviction)
  end
  S->>API: BindRequest N개 생성 (minMember를 다 놓을 때만)
  API->>B: watch BindRequest
  B->>API: PreBind (volume, DRA, GPU 공유) 후 pods/binding
  B->>API: BindRequest status 갱신
  API->>K: watch Pod (nodeName 설정됨)
  K->>K: 컨테이너 시작
```

1. 사용자가 Job을 만듭니다. Job controller가 Pod를 만들 때 KAI admission webhook이 Pod를 검증하고 필요하면 변환합니다(예: `gpu-fraction` 값 검사).
2. pod-grouper가 PodGroup을 만듭니다(2장).
3. scheduler는 `schedulePeriod` 주기로 사이클을 돕니다. 사이클마다 informer cache를 맞추고, 그 시점의 클러스터 상태를 **snapshot**으로 찍어 session을 엽니다([Scheduler Core Concepts](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/developer/scheduler-concepts.md)).
4. action이 정해진 순서로 실행됩니다. 각 action은 Job(PodGroup)마다 **Statement**에 가상 배치·가상 evict를 쌓고, 조건을 만족하면 commit, 아니면 discard합니다. gang 조건(`minMember`)을 못 채우면 commit하지 않으므로 Pod가 하나도 bind되지 않습니다([K5](test-scenarios.md#k5)).
5. commit하면 scheduler가 Pod마다 BindRequest를 만듭니다. 선점·회수가 필요하면 희생 Pod를 evict합니다.
6. binder가 BindRequest를 받아 plugin의 PreBind(volume binding, DRA, GPU 공유)를 실행하고 `pods/binding`을 호출합니다. 실패하면 BindRequest `backoffLimit`까지 다시 시도하고, 끝내 실패하면 BindRequest를 failed로 표시해 scheduler가 다시 배치하게 합니다.
7. Pod가 bind될 때까지 scheduler는 BindRequest를 "이미 배치된 것"으로 계산합니다. 그래서 다음 사이클이 같은 자리를 다른 Pod에 주지 않습니다.

> [!NOTE]
> **Statement**: action이 배치와 evict를 메모리에서 시험해 보는 transaction 같은 객체입니다(공식 문서 표현은 "transaction-like"). `Checkpoint`/`Rollback`/`Commit`/`Discard`를 지원합니다. `Pipeline`은 evict가 끝나기를 기다리는 자리에 Pod를 미리 배정하는 동작입니다.

## 4. 스케줄링 사이클 내부

### snapshot과 session

snapshot에는 Pod, Node, Queue, PodGroup, BindRequest 등 배치에 필요한 객체가 모두 들어갑니다. 한 사이클의 모든 판단이 같은 snapshot을 보므로 판단이 서로 어긋나지 않고, API 호출을 반복하지 않습니다. 대신 **클러스터 규모가 커지면 scheduler 메모리가 snapshot 크기에 비례해 늘어납니다**([Resource sizing](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/operator/resource-sizing.md)).

### action (실행 순서)

[Action Framework](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/developer/action-framework.md)와 [Scheduler Config Customization](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/operator/scheduler-config-customization.md)의 기본값입니다. priority가 큰 action이 먼저 실행됩니다. 덜 방해되는 action부터 시도합니다.

| 순서 | action(설정 이름) | priority | 하는 일 | 이 저장소에서 본 결과 |
|---|---|---|---|---|
| 1 | `allocate` | 500 | 빈 자원에 Pending Job을 배치. evict 없음 | [K0](test-scenarios.md#k0), [K5](test-scenarios.md#k5) |
| 2 | `consolidation` | 400 | fragmentation을 줄이려고 Pod를 옮김. 옮길 자리가 모두 있을 때만 commit. placement strategy가 spread이면 꺼짐 | (따로 확인 못 함) |
| 3 | `reclaim` | 300 | **Queue 사이** 회수. fair share·quota를 넘은 Queue의 preemptible Job을 evict | [K3](test-scenarios.md#k3), [K4](test-scenarios.md#k4) |
| 4 | `preempt` | 200 | **같은 Queue 안** 우선순위 선점 | [K2](test-scenarios.md#k2), [K11](test-scenarios.md#k11) |
| 5 | `stalegangeviction` | 100 | Running Pod가 `minMember`보다 적어진 gang을 grace period(기본 60s) 뒤 모두 evict | [N1](test-scenarios.md#n1) |

`SchedulingShard`의 `queueDepthPerAction`으로 action마다 한 사이클에 볼 Job 수를 제한할 수 있습니다(공식 문서 기준, 이 저장소에서 미검증).

### plugin

plugin은 session이 열릴 때(`OnSessionOpen`) callback을 등록합니다. Job 정렬(`AddJobOrderFn`), Queue 정렬(`AddQueueOrderFn`), 노드 필터(`AddPredicateFn`), 노드 점수(`AddNodeOrderFn`), 희생자 필터(`AddPreemptVictimFilterFn`, `AddReclaimVictimFilterFn`) 등입니다([Plugin Framework](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/developer/plugin-framework.md)). 기본 plugin과 priority는 다음과 같습니다(priority가 큰 plugin이 먼저 적용).

| plugin | priority | 하는 일 |
|---|---|---|
| `predicates` | 1900 | 노드 필터(kube-scheduler와 같은 종류의 조건) |
| `proportion` | 1800 | Queue fair share 계산, quota·limit 검사, reclaim 가능 여부(5장) |
| `priority` | 1700 | PriorityClass 값으로 Job 정렬 |
| `nodeavailability` | 1600 | 노드 사용 가능 여부 필터 |
| `resourcetype` | 1500 | 자원 종류 맞추기 |
| `podaffinity` | 1400 | Pod affinity/anti-affinity |
| `elastic` | 1300 | `minMember`를 넘는 Pod를 elastic 용량으로 취급 |
| `kubeflow`, `ray` | 1200, 1100 | 해당 workload 지원 |
| `subgrouporder`, `taskorder` | 1000, 900 | SubGroup·Pod 순서 |
| `nominatednode` | 800 | nominated node 선호 |
| `dynamicresources` | 700 | DRA |
| `minruntime` | 600 | Queue의 최소 실행 시간 전에는 선점·회수·consolidation 대상에서 뺌([MinRuntime](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/plugins/minruntime.md)) |
| `topology` | 500 | Topology CR 기준 배치 |
| `snapshot` | 400 | `/get-snapshot`으로 snapshot 제공(디버깅) |
| `gpupack` / `gpuspread` | 300 | 노드 **안에서** 어느 GPU에 fractional Pod를 놓을지(`placementStrategy.gpu`에 따라) |
| `nodeplacement` | 200 | **어느 노드**에 놓을지(binpack 기본 / spread) |
| `gpusharingorder` | 100 | GPU 공유 순서(binpack일 때만) |

`tainttoleration`은 기본 꺼짐입니다. 그 밖에 `gpujoborder`, `numa`, `nodeaffinity`, `nodeassignment`, `backgroundpods`, `nodelocalgreedy`, `multinodegang`, `reflectjoborder`가 `pkg/scheduler/plugins/factory.go`에 등록되어 있습니다(기본 활성 여부는 확인 못 함).

기본 `placementStrategy`가 GPU binpack이라서, 이 저장소의 fragmentation 테스트에서 KAI는 **설정 없이** 작은 Job을 모아 노드 2대를 통째로 비웠습니다([F1](test-scenarios.md#f1)).

### GPU 공유(fractional GPU)와 reservation Pod

Pod에 `nvidia.com/gpu` 대신 annotation `gpu-fraction: "0.5"`(또는 `gpu-memory`)를 달면 scheduler가 GPU 1장을 나눠 배치합니다([GPU Sharing](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/gpu-sharing/README.md)).

- kubelet과 device plugin은 소수 GPU를 모릅니다. 그래서 binder가 `kai-resource-reservation` namespace에 **reservation Pod**를 띄워 GPU 1장을 잡고, fractional Pod들을 그 GPU에 붙입니다. [G3b](test-scenarios.md#g3b)에서 Pod 2개가 같은 L4 GPU UUID(Universally Unique Identifier)를 보았고 reservation Pod `gpu-reservation-*`가 Running이었습니다.
- Queue 계산에서는 0.5 두 개가 GPU 1 unit입니다.
- 기본 mode `NonMemoryEnforced`는 **GPU 메모리를 격리하지 않습니다.** 메모리 상한이 필요하면 `HamiCore` 또는 `NvFractions` mode를 써야 합니다(공식 문서 기준, 이 저장소에서 미검증).

> [!NOTE]
> **MIG(Multi-Instance GPU)**: GPU를 하드웨어 수준으로 나누는 NVIDIA 기능입니다. KAI Queue에서는 `nvidia.com/mig-Xg.*` 하나를 X unit으로 셉니다. fractional GPU는 MIG와 달리 소프트웨어로 나눕니다.

### binder를 따로 둔 이유

공식 [Binder 문서](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/developer/binder.md)가 드는 이유는 세 가지입니다.

1. bind는 노드 상태 변화, API 서버 오류 등으로 실패할 수 있습니다. 같은 프로세스에서 실패하면 다른 Pod 스케줄링에 영향을 줍니다.
2. bind에는 API 호출이 여러 번 필요하고 DRA·volume이 있으면 느립니다. scheduler가 기다리지 않고 다음 Job으로 넘어갈 수 있습니다.
3. 실패한 bind의 재시도(backoff)를 scheduler와 분리합니다.

대가로 **BindRequest가 한꺼번에 많이 쌓이면 binder 메모리가 늘어납니다.** 공식 sizing 식도 binder 메모리를 전체 Pod 수와 처리 대기 BindRequest 수로 잡습니다. 이 저장소의 2,000 Job 테스트([L5](test-scenarios.md#l5))에서 binder가 OOMKilled(Out Of Memory로 종료)된 원인입니다(9장).

## 5. 쿼터·공정 분배·선점이 실제로 어떻게 계산되나

### Queue 필드

| 필드 | 의미 | 특수 값 |
|---|---|---|
| `quota` | 보장량(deserved). 항상 이 Queue에 줄 수 있어야 하는 양 | `-1` 무제한, `0`/생략 보장 없음 |
| `limit` | 상한 | `-1` 무제한, **`0`/생략이면 그 자원을 전혀 못 씀**(`OverLimit`) |
| `overQuotaWeight` | quota를 넘는 남는 자원을 같은 Queue `priority` 안에서 나눌 비율 | |
| `priority`(Queue) | 남는 자원을 어느 Queue에 먼저 줄지. quota 분배에는 영향 없음 | 이 저장소는 쓰지 않음(모두 같음) |

단위는 CPU millicore, memory MB(10⁶ byte), GPU unit입니다. 자원마다 따로 검사하므로 이 저장소의 Queue는 cpu·memory에도 `limit: -1`을 넣었습니다([manifests/kai/queues.yaml](../manifests/kai/queues.yaml)). Job은 **leaf Queue**에만 넣을 수 있습니다.

### preemptible과 non-preemptible

| | preemptible (PriorityClass 값 < 100) | non-preemptible (≥ 100) |
|---|---|---|
| 기본 PriorityClass | `train`(50), `build-preemptible`(75) | `build`(100), `inference`(125) |
| quota 초과(over-quota) 사용 | 가능(`limit`까지) | **불가.** 자기 Queue quota 안에서만 |
| 선점·회수 당함 | 당함 | 당하지 않음 |
| 같은 Queue의 낮은 Job 선점 | 가능 | 가능(quota 안 자리를 만들기 위해) |
| 다른 Queue에서 회수(reclaim) | 가능 | 하지 않음 |

PodGroup CRD에는 이 구분을 PriorityClass와 따로 정하는 `spec.preemptibility`(`preemptible`/`non-preemptible`/`semi-preemptible`) 필드가 있습니다. 생략하면 위 값 기준을 씁니다(공식 CRD 기준, 이 저장소에서 미검증).

### fair share 계산

[Fairness 문서](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/fairness/README.md)의 계산은 매 사이클 `proportion` plugin이 합니다. 부모 Queue부터 자식 Queue로 재귀적으로 내려갑니다.

1. **quota 단계**: 각 Queue에 `min(quota, 요청량)`을 줍니다. Queue `priority`는 보지 않습니다.
2. **over-quota 단계**: 남은 자원을 Queue `priority`가 높은 묶음부터, 같은 묶음 안에서는 `overQuotaWeight` 비율로 나눕니다. 각 Queue의 남은 요청량을 넘지 않게 나누고, 남으면 반복합니다.
3. **reclaim 판단**: `Allocated / FairShare`(saturation ratio)가 높은 Queue부터 회수 대상이 됩니다. 기본 전략은 두 가지입니다. fair share보다 적게 쓰는 Queue가 fair share를 넘은 Queue에서 회수하는 것(MaintainFairShare), quota보다 적게 쓰는 Queue가 quota를 넘은 Queue에서 회수하는 것(GuaranteeDeservedQuota)입니다. **quota 안에서 쓰는 자원은 기본적으로 회수되지 않습니다.**

### 이 저장소 Queue로 계산해 보기

`gpu-pool`(GPU quota 64) 아래 team-a 32 / team-b 16 / team-c 16, `limit` 64, `overQuotaWeight` 1, 모든 Job `train`(preemptible)입니다. 클러스터 GPU는 64장입니다.

| 테스트 | 요청량(A / B / C) | quota 단계 | over-quota 단계(남은 양 → 나눔) | fair share | 관찰 |
|---|---|---|---|---|---|
| [K3](test-scenarios.md#k3) B 제출 전 | 64 / 0 / 0 | 32 / 0 / 0 | 32 → A만 요청 | A 64 | A 64 사용 |
| [K3](test-scenarios.md#k3) B 제출 후 | 64 / 16 / 0 | 32 / 16 / 0 | 16 → A(남은 요청 32)에 16, B(남은 요청 0)는 0 | A 48, B 16 | A의 가장 최근 Job(a-4) **하나를 통째로** 회수, A 64 → 48, B 16 |
| [K4](test-scenarios.md#k4) | 96 / 96 / 0 | 32 / 16 / 0 | 16 → weight 1:1로 A 8, B 8 | A 40, B 24 | A 40, B 24 |

- K3에서 A는 fair share(48)보다 16장 많이 쓰고 B는 fair share(16)보다 16장 적게 쓰므로 `reclaim`이 A의 Job 하나(GPU 16장, Pod 2개)를 evict했습니다. 같은 이유로 C의 quota 16은 C가 요청하지 않는 동안 A와 B가 나눠 씁니다([K4](test-scenarios.md#k4)).
- [K0](test-scenarios.md#k0): team-a에 GPU 40장 Job 두 개를 넣으면 하나(40장)는 quota 32를 넘어 실행됩니다(`train`이라 가능). 다른 하나를 더하면 80장이 되어 `limit` 64를 넘으므로 `OverLimit`으로 대기합니다. GPU를 나눠 잡은 채 둘 다 멈추는 deadlock이 생기지 않습니다.
- [K2](test-scenarios.md#k2): A, B, C가 모두 quota 안에서 64장을 채운 상태입니다. 다른 Queue는 quota 안이라 회수할 수 없으므로 `reclaim`은 아무것도 하지 않습니다. `preempt`가 같은 Queue에서 `build-preemptible`(75)보다 낮은 `train`(50) Job 하나(a-low-2)의 Pod 2개를 함께 evict했습니다.
- [K11](test-scenarios.md#k11): `build`(100)는 non-preemptible이라 quota 32 안에서만 실행됩니다. A가 이미 32를 쓰고 있었으므로 같은 Queue의 `train` Job(a-2)을 선점해 자리를 만들었습니다.

> [!NOTE]
> **Queue priority와 workload priority는 다릅니다.** Queue `priority`는 Queue 사이 over-quota 분배 순서를 정하고, PriorityClass(workload priority)는 같은 Queue 안 정렬과 선점을 정합니다. 선점(`preempt`)은 Queue를 넘지 않습니다. Queue 사이에서 자원을 옮기는 것은 `reclaim`뿐입니다([Scheduling Deep Dive](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/scheduling-deep-dive/README.md)).

## 6. 이 저장소의 설정

| 항목 | 값 | 파일 |
|---|---|---|
| 설치 | `helm upgrade --install kai-scheduler oci://ghcr.io/kai-scheduler/kai-scheduler/kai-scheduler --version v0.22.0 -n kai-scheduler` | [scripts/phase2-kai.sh](../scripts/phase2-kai.sh) |
| Helm values | `global.nodeSelector.role: system`(KAI 구성 요소를 system node group에만 배치). 나머지는 기본값 | [manifests/kai/values.yaml](../manifests/kai/values.yaml) |
| Queue | `gpu-pool`(GPU quota 64, `limit` -1) 아래 team-a 32 / team-b 16 / team-c 16, `limit` 64, `overQuotaWeight` 1. cpu·memory `quota` 8000, `limit` -1. chart가 만든 `default-parent-queue`, `default-queue`도 함께 있음 | [manifests/kai/queues.yaml](../manifests/kai/queues.yaml) |
| Job | batch/v1 Indexed Job, `schedulerName: kai-scheduler`, Job·Pod label `kai.scheduler/queue`, Job annotation `kai.scheduler/batch-min-member` = Pod 수 | [scripts/phase2-kai.sh](../scripts/phase2-kai.sh) |
| PriorityClass | KAI 기본값 사용. low/normal = `train`(50), high = `build-preemptible`(75). 마감 controller의 HIGH = `build`(100) | [scripts/deadline-priority-controller.sh](../scripts/deadline-priority-controller.sh) (`BACKEND=kai`: LOW `train`, NORMAL `build-preemptible`, HIGH `build`) |
| `backoffLimit` | K0~K5, N1은 6, K9·K11은 0 | [test-results.md](test-results.md#phase-2-2-kai-scheduler-v0220) |
| 대규모(L5) | 부모 Queue `kwok-pool`(GPU quota 1,536) 아래 팀 Queue 16개(quota 96, `limit` -1), 모두 `train` | [test-scenarios.md](test-scenarios.md#l5) |

high에 `build`(100)가 아니라 `build-preemptible`(75)을 쓴 이유는 `build`가 non-preemptible이라 quota를 넘어 빌려 쓰지 못하기 때문입니다. 빌려 쓰기 시나리오([K3](test-scenarios.md#k3), [K4](test-scenarios.md#k4))와 같은 조건으로 맞추려고 모든 Job을 preemptible로 두었습니다.

### L5에서 resource를 올린 방법

[L5](test-scenarios.md#l5)는 기본 resource로 binder가 OOMKilled되어 멈췄습니다. binder를 request 1Gi / limit 2Gi, scheduler를 2Gi / 4Gi로 올린 뒤 다시 돌렸습니다. 올리는 위치는 `Config` CR `kai-config`의 `spec.<구성 요소>.service.resources`입니다. 실제로 실행한 명령은 저장소에 남아 있지 않아 (확인 못 함)이고, 아래는 공식 문서의 필드 경로를 따른 예시입니다.

```yaml
# kubectl edit config.kai.scheduler kai-config (예시)
spec:
  binder:
    service:
      resources:
        requests: {memory: 1Gi}
        limits: {memory: 2Gi}
  scheduler:
    service:
      resources:
        requests: {memory: 2Gi}
        limits: {memory: 4Gi}
```

Helm이 `Config`를 관리하면 Helm values(`binder.resources`, `scheduler.resources` 등)를 바꾸는 것이 맞습니다. 직접 patch하면 다음 `helm upgrade`에서 덮어쓸 수 있습니다([Resource sizing](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/operator/resource-sizing.md)).

## 7. 테스트에서 확인한 동작

모두 [test-results.md](test-results.md)에 있는 결과입니다.

| 동작 | 결과 | 테스트 |
|---|---|---|
| gang으로 deadlock 방지 | 3회 모두 한 Job만 Pod 10개 Running, 다른 Job은 0개(`OverLimit`) | [K0](test-scenarios.md#k0) |
| 같은 Queue 우선순위 선점 | low Job **하나의 Pod 2개를 함께** evict(필요한 16장만), team-a 32/32 유지 | [K2](test-scenarios.md#k2) |
| Queue 간 빌려 쓰기와 회수 | A의 가장 최근 Job 하나를 통째로 회수, 64 → 48 | [K3](test-scenarios.md#k3) |
| 공정 분배 | C의 빈 16장을 A 8 / B 8로 나눔(A 40, B 24). 전환 중에도 64장 모두 사용 | [K4](test-scenarios.md#k4) |
| 노드 부족 | "Resources were found for 7 pods while 8 are required"로 하나도 bind하지 않음. uncordon 30초 뒤 8개 Running | [K5](test-scenarios.md#k5) |
| PodGroup 우선순위 직접 변경 | pod-grouper가 15초 안에 `train`으로 되돌림. 되돌리기 전 잠깐 사이에 선점이 일어남. Job label `priorityClassName`은 PodGroup에 반영되지 않음 | [K9](test-scenarios.md#k9) |
| Pending Job 다시 만들기(마감 controller) | a-urgent만 `build`로 재생성되어 a-2를 gang 단위로 선점. 실행 중인 a-1은 건너뜀. 선점된 a-2는 `backoffLimit: 0`이라 Job Failed | [K11](test-scenarios.md#k11) |
| 실행 중 노드 장애 | "Workload doesn't meet the minimum required number of pods (8)"로 남은 Pod를 모두 evict, GPU 반환. 하지만 batch/v1 Job이 `BackoffLimitExceeded`로 **Failed**(evict된 Pod 9개가 실패로 집계) | [N1](test-scenarios.md#n1) |
| GPU fragmentation | 기본 설정으로 빈 노드 2대 확보, GPU 8장 Job 2/2 Running | [F1](test-scenarios.md#f1) |
| fractional GPU | `gpu-fraction: 0.5` Pod 2개가 같은 L4에서 실행, reservation Pod가 GPU 1장을 잡음. 메모리 상한은 강제되지 않음 | [G3b](test-scenarios.md#g3b) |
| 2,000 Job 처리 | 기본 binder 메모리 limit(200Mi)에서 OOMKilled 15회로 멈춤. binder 1Gi/2Gi, scheduler 2Gi/4Gi로 올린 뒤 600초에 1,858개 bind(+58개 완료됐지만 Pod 기록 없음), p50/p90/p99 322/531/571초 | [L5](test-scenarios.md#l5) |

[N1](test-scenarios.md#n1)의 evict 메시지는 `stalegangeviction` action의 동작(Running Pod가 `minMember`보다 적은 gang을 모두 evict)과 맞습니다.

## 8. 확장 지점

| 방법 | 내용 | 이 저장소 |
|---|---|---|
| scheduler plugin | `framework.Plugin`(`Name`, `OnSessionOpen`, `OnSessionClose`)을 구현하고 `framework.RegisterPluginBuilder`로 등록합니다. **외부 plugin을 꽂는 방법이 없어** fork하거나 다시 빌드해야 합니다. 켜기와 순서는 `SchedulingShard` `spec.plugins.<이름>: {enabled, priority, arguments}`로 정합니다 | 예제 코드만, 미빌드 [custom-scheduling.md 4-2](custom-scheduling.md#4-2-kai-scheduler) |
| action 설정 | `SchedulingShard` `spec.actions.<이름>.enabled`/`priority`로 끄거나 순서를 바꿈 | 미검증 |
| binder plugin | `Validate`/`Mutate`/`PreBind`/`PostBind` interface. 기본 `volumebinding`(300), `dynamicresources`(200), `gpusharing`(100), `hamicore`(50, 기본 꺼짐). `Config` `spec.binder.plugins`로 설정 | 미검증 |
| pod-grouper plugin | workload 종류별 grouping 로직(`pkg/podgrouper/podgrouper/plugins/`). 새 CRD를 gang으로 묶으려면 plugin 추가나 `kai.scheduler/skip-podgrouper` + 직접 만든 PodGroup | 미검증 |
| 외부 controller (Job 다시 만들기) | PodGroup 변경은 pod-grouper가 되돌리므로([K9](test-scenarios.md#k9)), **아직 bind된 Pod가 없는 Job만** 더 높은 PriorityClass로 delete → create | ✅ [K11](test-scenarios.md#k11), [scripts/deadline-priority-controller.sh](../scripts/deadline-priority-controller.sh) |
| annotation·Queue 필드 | `kai.scheduler/batch-min-member`, `kai.scheduler/topology*`, `kai.scheduler/preemption-delay`(Pending Job이 evict를 일으키기 전에 기다릴 시간), `kai.scheduler/staleness-grace-period`(stale gang을 evict하기 전 기다릴 시간), Queue `preemptMinRuntime`·`reclaimMinRuntime` | `batch-min-member`만 사용 |

> [!NOTE]
> **`preemption-delay`와 `minruntime`은 방향이 반대입니다.** `kai.scheduler/preemption-delay`는 **선점하는 쪽**(Pending Job)이 정해진 시간 동안 evict를 일으키지 않게 합니다. autoscaler가 노드를 추가할 시간을 주려는 기능입니다. `preemptMinRuntime`·`reclaimMinRuntime`은 **선점당하는 쪽**(Running Job)을 시작 후 일정 시간 보호합니다([Preemption Delay](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/preemption-delay/README.md), 공식 문서 기준, 이 저장소에서 미검증).

정렬 함수 자체를 바꾸는 정책(마감 순서 등)은 plugin이 필요하고, 우선순위 단계만 바꾸면 되는 정책은 Job 다시 만들기로 됩니다. 비교는 [custom-scheduling.md](custom-scheduling.md)와 [policy-support.md](policy-support.md)에 있습니다.

## 9. 운영할 때 주의할 점

- **binder·scheduler 메모리를 규모에 맞게 올립니다.** 기본값으로는 GPU 1,536장, Job 2,000개 규모에서 binder가 OOMKilled되어 처리가 멈췄습니다([L5](test-scenarios.md#l5)). 공식 [Resource sizing](https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/operator/resource-sizing.md)의 500노드 profile은 binder memory request/limit 3Gi/4Gi, scheduler 4Gi/7Gi입니다. 공식 계산식으로 시작하고 실제 부하로 확인합니다.
- **PodGroup은 pod-grouper 소유입니다.** PodGroup을 직접 고치면 되돌아갑니다([K9](test-scenarios.md#k9)). 우선순위·queue·`minMember`는 Job(최상위 owner)에서 바꾸거나 Job을 다시 만들어야 합니다([K11](test-scenarios.md#k11)). 공식 문서는 최상위 owner의 `priorityClassName` label로 기본 우선순위를 덮어쓸 수 있다고 하지만, 이미 PodGroup이 있는 Job에 label을 붙였을 때는 반영되지 않았습니다([K9](test-scenarios.md#k9)).
- **`batch-min-member` annotation을 빠뜨리면 gang이 아닙니다.** batch/v1 Job의 `minMember` 기본값은 1입니다.
- **batch/v1 Job에서는 evict가 Pod 실패로 집계됩니다.** KAI는 선점·장애 때 gang 전체를 evict하지만 Job을 suspend하지 않습니다. 그래서 `backoffLimit`을 넘으면 Job이 Failed가 됩니다([N1](test-scenarios.md#n1), [K11](test-scenarios.md#k11)). Job에 [`podFailurePolicy`](https://kubernetes.io/docs/concepts/workloads/controllers/job/#pod-failure-policy)를 넣어 `DisruptionTarget` condition을 `Ignore`로 처리하면 재시도될 가능성이 있지만 이 저장소에서는 테스트하지 않았습니다. Kueue는 Job을 suspend하므로 이 문제가 없었습니다.
- **fractional GPU는 기본으로 메모리를 격리하지 않습니다.** 같은 GPU의 Pod 하나가 메모리를 다 쓰면 다른 Pod가 OOM이 날 수 있습니다([G3b](test-scenarios.md#g3b)). 격리가 필요하면 `HamiCore`나 `NvFractions` mode를 검토합니다(공식 문서 기준, 이 저장소에서 미검증).
- **non-preemptible(`build`, `inference`)은 quota 안에서만 실행됩니다.** quota가 작은 Queue에 `build` Job을 넣으면 클러스터에 빈 GPU가 있어도 Pending일 수 있습니다.
- **`limit`을 생략하면 0입니다.** Queue에 cpu·memory `limit`을 빠뜨리면 GPU Job도 `OverLimit`으로 멈춥니다. 쓰지 않을 자원도 `limit: -1`을 넣습니다.
- **KAI 밖 Pod도 GPU를 가져갈 수 있습니다.** `schedulerName`이 다른 Pod는 kube-scheduler가 배치하므로 KAI의 Queue 계산에 들어가지 않습니다. GPU 노드를 KAI 전용으로 쓰려면 Kueue의 [S7b](test-scenarios.md#s7b)처럼 [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/)로 막는 방법이 있습니다(KAI 조합은 이 저장소에서 미검증).

## 참고자료

- KAI Scheduler 저장소 (v0.22.0): https://github.com/kai-scheduler/KAI-Scheduler/tree/v0.22.0
- Scheduler Core Concepts: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/developer/scheduler-concepts.md
- Action Framework: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/developer/action-framework.md
- Plugin Framework: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/developer/plugin-framework.md
- Binder: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/developer/binder.md
- Pod Grouper: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/developer/pod-grouper.md
- Operator: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/operator/README.md
- Scheduling Shards: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/operator/scheduling-shards.md
- Scheduler Config Customization: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/operator/scheduler-config-customization.md
- Resource sizing: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/operator/resource-sizing.md
- Scheduling Queues: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/queues/README.md
- Fairness: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/fairness/README.md
- Workload Priority: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/priority/README.md
- Scheduling Deep Dive: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/scheduling-deep-dive/README.md
- Batch Scheduling: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/batch/README.md
- GPU Sharing: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/gpu-sharing/README.md
- Topology: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/topology/README.md
- MinRuntime plugin: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/plugins/minruntime.md
- Stale Grace Period: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/staleness-grace-period/README.md
- Preemption Delay: https://github.com/kai-scheduler/KAI-Scheduler/blob/v0.22.0/docs/preemption-delay/README.md
- Kubernetes Job Pod failure policy: https://kubernetes.io/docs/concepts/workloads/controllers/job/#pod-failure-policy
