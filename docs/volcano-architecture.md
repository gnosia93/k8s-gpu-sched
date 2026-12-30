# Volcano 아키텍처

[← README](../README.md) · [스케줄러별 아키텍처 비교](architecture.md)

이 문서는 이 저장소에서 테스트한 [Volcano](https://volcano.sh/docs/home/architecture/) v1.16.1의 내부 구조를 설명합니다. Volcano는 kube-scheduler를 대신하는 별도 스케줄러입니다. 주기마다 session을 열고, 설정한 순서대로 action을 실행하고, 판단 규칙은 plugin에서 가져옵니다. 개요는 [architecture.md 3장](architecture.md#3-volcano)에 있고, 여기서는 그 안에서 실제로 무엇이 계산되는지와 테스트 결과가 왜 그렇게 나왔는지를 다룹니다.

> [!NOTE]
> 출처 표시: 공식 문서나 소스에서 확인했지만 이 저장소에서 테스트하지 않은 내용은 "(공식 문서 기준, 이 저장소에서 미검증)" 또는 "(v1.16.1 소스 기준, 이 저장소에서 미검증)"으로 적었습니다. 소스는 [volcano-sh/volcano v1.16.1 태그](https://github.com/volcano-sh/volcano/tree/v1.16.1)입니다.

## 1. 구성 요소

Helm chart `volcano-sh/volcano` 1.16.1을 [manifests/volcano/values.yaml](../manifests/volcano/values.yaml)로 설치했습니다([scripts/phase2-volcano.sh](../scripts/phase2-volcano.sh) `install`). 기본으로 켜지는 구성 요소는 아래 셋입니다.

| 구성 요소 (Deployment) | 이미지 | 하는 일 |
|---|---|---|
| `volcano-scheduler` | `volcanosh/vc-scheduler` | PodGroup 단위로 Pod를 노드에 bind하고, 선점·회수 때 Pod를 evict합니다. `--schedule-period`(chart 기본값 `1s`)마다 session을 한 번 실행합니다 |
| `volcano-controllers` | `volcanosh/vc-controller-manager` | controller 묶음입니다. Volcano Job(job), PodGroup(podgroup), Queue(queue), CronJob, JobFlow, garbage collector, HyperNode 등의 controller가 들어 있습니다(`pkg/controllers` 기준). PodGroup controller는 PodGroup이 없는 Pod에 PodGroup을 만듭니다 |
| `volcano-admission` | `volcanosh/vc-webhook-manager` | admission webhook입니다. chart 기본값 `enabled_admissions`는 `/jobs/mutate, /jobs/validate, /podgroups/validate, /queues/mutate, /queues/validate, /hypernodes/validate, /cronjobs/validate`입니다. 인증서는 `volcano-admission-init` Job이 만듭니다 |

> [!NOTE]
> **admission webhook**: API 서버가 객체를 etcd에 저장하기 전에 동기로 호출하는 HTTP 서비스입니다. 기본값을 넣거나(mutating) 검증만(validating) 하고, 스케줄링은 하지 않습니다([architecture.md 0장](architecture.md#0-공통-api-서버-요청-처리와-watch)).

선택 구성 요소는 이 저장소에서 쓰지 않았습니다: `volcano-agent`(DaemonSet, colocation용), `volcano-agent-scheduler`, 별도 `volcano-hypernode-controller`(chart 기본값 `hypernode_controller_mode: controller-manager`라서 HyperNode controller는 `volcano-controllers` 안에서 돕니다). CLI(Command Line Interface)로는 `vcctl`이 있습니다.

## 2. API 객체(CRD)

Volcano가 설치하는 CRD(Custom Resource Definition) 가운데 이 문서와 관련 있는 것만 적었습니다.

| 객체 | API(Application Programming Interface) 그룹/버전 | 역할 | 이 저장소에서 |
|---|---|---|---|
| [PodGroup](https://volcano.sh/docs/concepts/podgroup/) | `scheduling.volcano.sh/v1beta1` | gang 단위입니다. `minMember`(최소 Pod 수), `minResources`(최소 자원), `queue`, `priorityClassName`을 가집니다. 스케줄러는 PodGroup을 Job 하나로 봅니다 | 사용(모든 V 테스트) |
| [Queue](https://volcano.sh/docs/concepts/queue/) | `scheduling.volcano.sh/v1beta1` | 클러스터 범위 대기열이자 자원 분할 단위입니다. `weight`, `deserved`, `capability`, `guarantee`, `reclaimable`, `priority`, `parent` | team-a/b/c, kueue-admitted |
| [Volcano Job](https://volcano.sh/docs/concepts/volcanojob/) | `batch.volcano.sh/v1alpha1` | 여러 task(Pod template)와 `minAvailable`, `policies`(이벤트 → 동작)를 가진 Job입니다. controller가 PodGroup과 Pod를 만듭니다 | 사용 안 함 |
| Command | `bus.volcano.sh/v1alpha1` | 대상 객체(`target`)에 동작(`action`, 예: `AbortJob`, `RestartJob`)을 보내는 메시지 객체입니다. `vcctl`이 씁니다 | 사용 안 함 |
| HyperNode | `topology.volcano.sh/v1alpha1` | 네트워크 토폴로지(스위치 계층)를 나타냅니다. [network topology aware scheduling](https://volcano.sh/docs/keyfeatures/networktopologyaware/)에 씁니다 | 사용 안 함 |
| NamespaceQueue, CronJob 등 | `scheduling.volcano.sh/v1beta1`, `batch.volcano.sh/v1alpha1` | namespace 범위 큐, 주기 실행 Job | 사용 안 함 |

```mermaid
flowchart LR
  BJ["batch/v1 Job<br/>(schedulerName: volcano)"] -->|"Job controller"| POD[Pod]
  VJ["Volcano Job<br/>(batch.volcano.sh)"] -->|"Volcano Job controller"| POD
  VJ -->|"PodGroup 자동 생성"| PG
  POD -->|"annotation<br/>scheduling.k8s.io/group-name"| PG["PodGroup<br/>(minMember, minResources)"]
  PG -->|"spec.queue"| Q["Queue<br/>(deserved, capability)"]
  PG -->|"spec.priorityClassName"| PC["PriorityClass<br/>(scheduling.k8s.io)"]
  Q -->|"spec.parent"| QR["root Queue"]
  CMD["Command"] -.->|"target"| VJ
  HN["HyperNode"] -.->|"networkTopology"| PG
```

**batch/v1 Job이 PodGroup을 얻는 방법.** 두 가지가 있습니다.

1. **이 저장소 방식: PodGroup을 먼저 만들고 Pod annotation으로 연결합니다.** [scripts/phase2-volcano.sh](../scripts/phase2-volcano.sh)의 `submit`은 PodGroup(`minMember` = Pod 수, `queue`, `priorityClassName`, `minResources.nvidia.com/gpu` = 전체 GPU(Graphics Processing Unit) 수)을 만든 뒤, Pod template에 `schedulerName: volcano`와 annotation `scheduling.k8s.io/group-name: <PodGroup 이름>`을 넣은 batch/v1 Indexed Job을 만듭니다. PodGroup controller는 이 annotation이 있는 Pod에 PodGroup을 따로 만들지 않습니다.
2. **자동 생성 (v1.16.1 소스 기준, 이 저장소에서 미검증).** PodGroup controller는 `schedulerName`이 Volcano인데 annotation이 없는 Pod를 보면 `podgroup-<owner UID(Unique Identifier)>` 이름으로 PodGroup을 만들고 Pod에 annotation을 붙입니다. 이때 `minMember`는 owner의 annotation `scheduling.volcano.sh/group-min-member`가 없으면 **1**입니다. 즉 annotation 없이 batch/v1 Job만 넣으면 gang이 걸리지 않습니다. queue는 Pod annotation `scheduling.volcano.sh/queue-name`으로 정합니다.

> [!NOTE]
> **PriorityClass**: Kubernetes의 [우선순위 객체](https://kubernetes.io/docs/concepts/scheduling-eviction/pod-priority-preemption/)입니다. Volcano는 별도 우선순위 CRD가 없고 PodGroup `spec.priorityClassName`으로 PriorityClass를 참조합니다. 이 저장소는 `vc-high`(1000), `vc-normal`(500), `vc-low`(100)를 씁니다([priorities.yaml](../manifests/volcano/priorities.yaml)).

## 3. Job 하나가 실행되기까지

이 저장소의 batch/v1 Job + PodGroup 경로입니다.

```mermaid
sequenceDiagram
  participant U as 사용자(스크립트)
  participant API as kube-apiserver
  participant ADM as volcano-admission
  participant JC as Job controller
  participant VS as volcano-scheduler
  participant K as kubelet
  U->>API: PodGroup 생성
  API->>ADM: /podgroups/validate
  U->>API: batch/v1 Job 생성<br/>(schedulerName, group-name)
  JC->>API: Pod 생성 (Pending)
  loop schedule period (기본 1s)
    API-->>VS: watch: Pod, PodGroup, Queue, Node
    VS->>VS: session open (cache snapshot)
    VS->>VS: enqueue: Pending → Inqueue
    VS->>VS: allocate: minMember 모두 놓이면 commit
    VS->>API: pods/binding (Pod마다)
    VS->>API: session close: PodGroup status
  end
  API-->>K: watch: Pod (nodeName)
  K->>K: 컨테이너 시작
```

1. **PodGroup 생성.** 처음 phase는 `Pending`입니다.
2. **Pod 생성.** batch/v1 Job은 Kubernetes Job controller가 Pod를 바로 만듭니다. Volcano Job은 PodGroup이 `Inqueue`가 된 뒤에야 controller가 Pod를 만듭니다(공식 문서 기준, 이 저장소에서 미검증). 그래서 batch/v1 Job에서는 PodGroup이 `Pending`이어도 Pod가 이미 Pending 상태로 있습니다.
3. **enqueue.** PodGroup의 `minResources`가 없거나, plugin의 `JobEnqueueableFn` 투표를 통과하면 `Inqueue`로 바꿉니다. 이 저장소에서는 capacity plugin이 Queue 상한을 봅니다([5장](#5-쿼터공정-분배선점이-실제로-어떻게-계산되나)). 실제 노드의 빈자리는 여기서 보지 않습니다.
4. **allocate.** `Inqueue` PodGroup의 Pod마다 노드를 고릅니다. 결과는 바로 반영하지 않고 statement에 모읍니다. gang plugin의 `JobReadyFn`이 "`minMember`개가 다 놓였다"고 답할 때만 commit하고, 아니면 버립니다. 그래서 일부만 bind되는 일이 없습니다([V5](test-scenarios.md#v5)).
5. **bind.** commit된 Pod마다 `pods/binding`을 호출합니다. bind는 스케줄러가 직접 합니다(KAI처럼 별도 binder가 없음).
6. **session close.** PodGroup status를 다시 계산해 씁니다. 놓지 못한 PodGroup에는 condition `Unschedulable`(reason `NotEnoughResources`, 메시지 예: `1/8 tasks in gang unschedulable`)을, 놓은 PodGroup에는 `Scheduled`를 씁니다.

PodGroup phase([공식 문서](https://volcano.sh/docs/concepts/podgroup/))는 아래처럼 바뀝니다. v1.16.1 소스의 계산 방식도 함께 적었습니다.

| phase | 뜻 | 계산 방식(v1.16.1 소스) | 이 저장소에서 본 예 |
|---|---|---|---|
| `Pending` | 접수됐지만 아직 enqueue를 통과하지 못함 | 배치된 Pod < `minMember`이고 아직 `Inqueue`가 아님 | [V0](test-scenarios.md#v0)에서 뒤에 온 Job(Queue 상한 초과) |
| `Inqueue` | enqueue 통과, bind 대기 | enqueue action이 설정 | [V5](test-scenarios.md#v5) cordon 중, [V2](test-scenarios.md#v2) 선점당한 low |
| `Running` | `minMember`개 이상 배치됨 | 배치된 Pod ≥ `minMember` | 대부분 |
| `Unknown` | 일부는 Running인데 나머지를 배치하지 못함 | Running Pod가 있고 이번 session에서 Unschedulable | [N1](test-scenarios.md#n1), [V3](test-scenarios.md#v3), [V9](test-scenarios.md#v9) |
| `Completed` | 배치된 Pod가 모두 끝남 | - | - |

## 4. 스케줄링 사이클 내부

```mermaid
flowchart LR
  T["schedule period<br/>(1s)"] --> O["OpenSession<br/>cache snapshot<br/>plugin.OnSessionOpen"]
  O --> A1[enqueue] --> A2[allocate] --> A3[preempt] --> A4[reclaim] --> A5[backfill]
  A5 --> C["CloseSession<br/>plugin.OnSessionClose<br/>PodGroup·Queue status"]
  A1 & A2 & A3 & A4 & A5 <-.->|"hook 호출"| P["plugins<br/>(tier 순서)"]
```

**session.** `runOnce`가 주기마다 `OpenSession`을 호출합니다. scheduler cache는 watch로 Pod, PodGroup, Queue, Node를 계속 받아 두고, session은 그 시점의 snapshot(Job, Node, Queue, HyperNode)을 복사해서 씁니다. 그다음 설정의 plugin마다 `OnSessionOpen`을 호출합니다. plugin은 여기서 자기 hook 함수를 session에 등록합니다. action을 설정 순서대로 실행한 뒤 `CloseSession`에서 plugin의 `OnSessionClose`를 부르고 PodGroup·Queue status를 갱신합니다(`pkg/scheduler/scheduler.go`, `framework/framework.go` 기준). 스케줄러 설정 파일은 감시하다가 바뀌면 다시 읽습니다(v1.16.1 소스 기준, 이 저장소에서 미검증).

> [!NOTE]
> **session**: Volcano 스케줄러가 한 번의 스케줄링 사이클 동안 쓰는 작업 공간입니다. snapshot과 plugin hook 목록을 담고, 사이클이 끝나면 버립니다. **statement**: session 안에서 allocate·evict 같은 동작을 모아 두었다가 한꺼번에 commit하거나 discard하는 단위입니다.

**action.** v1.16.1에 등록된 action은 `enqueue`, `allocate`, `preempt`, `reclaim`, `backfill`, `gangpreempt`, `gangreclaim`, `shuffle`입니다(`pkg/scheduler/actions/factory.go`). 설정의 `actions` 문자열에 적은 것만 그 순서대로 실행합니다([Actions](https://volcano.sh/docs/scheduler/actions/)).

| action | 하는 일 | 이 저장소 |
|---|---|---|
| `enqueue` | Pending PodGroup 중 `JobEnqueueableFn`을 통과한 것을 `Inqueue`로 | 켬 |
| `allocate` | Inqueue PodGroup의 Pod를 노드에 배치. `PredicateFn`으로 거르고 `NodeOrderFn`으로 점수. `JobReadyFn`이 참이면 commit | 켬 |
| `preempt` | **같은 Queue 안에서** 자원이 모자란(starving) Job을 위해 우선순위가 낮은 Pod를 evict | 켬(기본 설정에 없음) |
| `reclaim` | **다른 Queue**가 `deserved`보다 많이 쓰고 있으면 그 Queue의 Pod를 evict해서 회수. 대상 Queue가 `reclaimable: true`여야 함 | 켬(기본 설정에 없음) |
| `backfill` | 자원 요청이 없는(BestEffort) Pod를 배치 | 켬 |
| `gangpreempt`, `gangreclaim` | Job 단위(bundle)로 희생 대상을 골라 evict하는 새 action. 기존 `preempt`/`reclaim`과 같이 넣으면 안 됨([설계 문서](https://github.com/volcano-sh/volcano/blob/v1.16.1/docs/design/gang-aware-eviction-design.md)) | 끔(v1.16.1 소스 기준, 이 저장소에서 미검증) |

**plugin과 tier.** plugin은 `tiers[].plugins[]`에 적습니다. 여러 plugin이 같은 hook을 등록하면 session이 결과를 합칩니다. 정렬 hook(`JobOrderFn` 등)은 앞 plugin이 우열을 가리면 거기서 끝나고, 같으면 다음 plugin으로 넘어갑니다. 희생 대상 hook(`PreemptableFn`, `ReclaimableFn`)은 **같은 tier 안에서는 교집합**을 쓰고, 그 tier가 대상을 하나라도 정하면 다음 tier는 보지 않습니다. tier의 결과가 비면 다음 tier로 넘어갑니다(`framework/session_plugins.go`). plugin마다 `enablePreemptable: false`처럼 hook 단위로 끌 수 있고, 적지 않은 hook은 켜진 것으로 봅니다(`plugins/defaults.go`).

이 저장소 설정의 plugin이 등록하는 주요 hook입니다(v1.16.1 소스 기준).

| hook | 쓰는 action | 등록하는 plugin(이 저장소 설정) |
|---|---|---|
| `JobOrderFn` | enqueue, allocate, preempt, reclaim | priority(PodGroup 우선순위), gang(아직 Ready가 아닌 Job 먼저), drf |
| `QueueOrderFn` | enqueue, allocate, reclaim | capacity(`deserved` 대비 사용 비율) |
| `TaskOrderFn` | allocate, preempt | priority(Pod 우선순위) |
| `JobValidFn` | allocate | gang(유효 Pod 수 < `minMember`면 건너뜀) |
| `JobEnqueueableFn` | enqueue | capacity |
| `AllocatableFn` | allocate | capacity(Queue 상한) |
| `PredicateFn` / `NodeOrderFn` | allocate, preempt, reclaim | predicates / nodeorder, binpack |
| `JobReadyFn`, `JobPipelinedFn` | allocate, preempt, reclaim | gang |
| `JobStarvingFns` | preempt, reclaim | priority, gang |
| `PreemptableFn` | preempt | priority, conformance (gang·drf는 `enablePreemptable: false`라 꺼짐) |
| `ReclaimableFn` | reclaim | gang, conformance, capacity |
| `PreemptiveFn` | reclaim | capacity(회수하는 쪽 Queue가 `deserved` 안인지) |

> [!NOTE]
> **DRF(Dominant Resource Fairness)**: Job마다 가장 많이 쓰는 자원(dominant resource)의 점유율을 계산해 그 값이 작은 Job을 먼저 두는 공정 분배 방식입니다. [drf plugin](https://volcano.sh/docs/scheduler/plugins/drf/)이 구현합니다. **conformance**: `kube-system` namespace와 `system-cluster-critical`·`system-node-critical` PriorityClass Pod를 희생 대상에서 빼는 plugin입니다.

**gang plugin이 `minMember`를 지키는 방법**([gang](https://volcano.sh/docs/scheduler/plugins/gang/), v1.16.1 소스 기준).

- `JobValidFn`: 유효한 Pod 수가 `minMember`보다 적으면 allocate에서 아예 건너뜁니다.
- `JobReadyFn`: 이번 session에서 배치된 Pod(이미 Running 포함)가 `minMember` 이상인지 봅니다. allocate는 이 값이 참일 때만 statement를 commit합니다.
- `PreemptableFn`/`ReclaimableFn`: Job의 Ready Pod 수가 `minMember`보다 **많을 때만** 그 초과분을 희생 대상으로 허용합니다. `minMember` = Pod 수인 이 저장소 Job에서는 하나도 허용하지 않는 셈입니다.
- `OnSessionClose`: Ready가 아닌 Job에 `Unschedulable` condition을 씁니다.

## 5. 쿼터·공정 분배·선점이 실제로 어떻게 계산되나

Queue의 몫(`deserved`)을 정하는 plugin은 둘이고, **같이 켤 수 없습니다**([capacity plugin 가이드](https://volcano.sh/docs/userguide/user_guide_how_to_use_capacity_plugin/)).

| | [proportion](https://volcano.sh/docs/scheduler/plugins/proportion/) (chart 기본값) | capacity (이 저장소) |
|---|---|---|
| `deserved`를 정하는 방법 | `weight` 비율로 계산. 남은 자원 × (weight / 전체 weight)을 나누고, 요청보다 많이 받은 Queue의 몫을 다시 나누기를 반복 | Queue `spec.deserved`에 자원별로 직접 적음 |
| 쓰는 Queue 필드 | `weight`, `capability`, `guarantee` | `deserved`, `capability`, `guarantee` |
| 상한 | `realCapability` = min(`capability`, 전체 − 다른 Queue의 `guarantee` 합) | 같음 |
| 회수 대상 | 할당량이 `deserved`를 넘는 Queue의 Pod | 같음. 자원 차원별로 판단 |
| 계층 Queue | - | `enableHierarchy: true`로 지원(공식 문서 기준, 이 저장소에서 미검증) |

> [!NOTE]
> **deserved / capability / guarantee**([Queue](https://volcano.sh/docs/concepts/queue/)): `deserved`는 Queue가 받아야 할 몫이고, 이보다 많이 쓰면 다른 Queue가 회수할 수 있습니다. `capability`는 넘을 수 없는 상한입니다. `guarantee`는 다른 Queue가 쓸 수 없게 떼어 두는 양입니다. `reclaimable`은 이 Queue가 `deserved`를 넘겨 쓴 몫을 다른 Queue가 회수해도 되는지이고 기본값은 `true`입니다.

**이 저장소의 Queue**([큐 구성](test-scenarios.md#queue-config)): 가짜 GPU 노드 8대 × 8 = 64장. `guarantee`는 없습니다.

| Queue | `deserved` GPU | `capability` GPU | `realCapability` GPU |
|---|---|---|---|
| team-a | 32 | 64 | min(64, 64 − 0) = 64 |
| team-b | 16 | 64 | 64 |
| team-c | 16 | 64 | 64 |

**enqueue 단계의 예.** capacity의 `JobEnqueueableFn`은 PodGroup `minResources`를 Queue `realCapability`와 비교합니다. [V0](test-scenarios.md#v0)에서 team-a에 40장 Job 2개를 넣자 하나는 `Running`, 다른 하나는 `Pending`(enqueue 통과 못 함)이었습니다. 두 Job을 합친 80장이 상한 64를 넘습니다. [V5](test-scenarios.md#v5)의 64장 Job은 상한 안이라 `Inqueue`가 됐지만 노드 1대가 cordon되어 allocate가 하나도 bind하지 못했습니다. 즉 enqueue는 쿼터만 보고, 실제 노드 자리는 allocate가 봅니다.

**reclaim 계산 예 ([V3](test-scenarios.md#v3), `backoffLimit: 6`).**

1. team-a가 a-1~a-4(Pod 2 × GPU 8)로 64장을 씁니다. team-a의 `deserved`는 32이므로 32장을 빌려 쓰는 상태입니다.
2. team-b가 b-1(16장)을 넣습니다. enqueue를 통과해 `Inqueue`가 되지만 빈 GPU가 없어 allocate는 실패합니다.
3. reclaim action이 b-1을 starving Job으로 고릅니다. capacity `PreemptiveFn`은 team-b가 회수 후 16 ≤ `deserved` 16이므로 회수해도 된다고 답합니다.
4. 희생 후보는 `reclaimable: true`인 다른 Queue의 Running Pod입니다. tier 1의 gang `ReclaimableFn`은 a-1~a-4가 모두 Ready 2 = `minMember` 2라서 하나도 허용하지 않습니다. 결과가 비어 tier 2로 넘어가고, capacity `ReclaimableFn`이 "team-a 할당 64 > `deserved` 32"로 team-a Pod를 허용합니다(v1.16.1 소스 기준 해석. 이 경로를 따로 추적하지는 않았습니다).
5. reclaim은 b-1의 **Pod(task) 하나마다** 노드를 돌며, 그 Pod가 들어갈 만큼만 그 노드의 희생 Pod를 evict합니다. b-1의 Pod 2개가 서로 다른 노드에 자리를 얻으면서 a-3과 a-4에서 Pod가 1개씩 빠졌습니다.
6. 결과: team-a 64 → 48, team-b 16. 필요한 16장만 회수했습니다. [로그](../results/phase2-volcano-backoff6/v3-borrow-reclaim.md)의 180초 snapshot에서 a-3, a-4는 각각 Running 1 + Pending 1(PodGroup `Unknown`)이었습니다.

**evict가 Pod 단위인 이유.** `preempt`와 `reclaim`은 희생 대상을 Job이 아니라 Pod(task) 목록으로 받고, 노드별로 "선점하는 Pod 하나가 들어갈 때까지" evict합니다. gang 보호는 gang plugin의 hook 하나뿐인데, 이 저장소 설정에서는 preempt 쪽이 `enablePreemptable: false`로 꺼져 있고 reclaim 쪽은 tier 2로 넘어가면 적용되지 않습니다. 그래서 Pod가 여러 Job에서 하나씩 빠질 수 있습니다.

- [V2](test-scenarios.md#v2): 같은 Queue에서 vc-high가 들어오자 priority `PreemptableFn`이 vc-low Pod를 허용했습니다. `backoffLimit: 6`에서는 low Job 하나(16장)만 선점됐습니다.
- [V9](test-scenarios.md#v9), [V11](test-scenarios.md#v11): a-1, a-2에서 Pod가 하나씩 evict되어 두 PodGroup이 `Unknown`(1/2)으로 GPU 16장을 쥐고 남았습니다.
- 반대로 gang의 `enablePreemptable`을 켜면, `minMember` = Pod 수인 Job은 희생 대상이 되지 않아 선점 자체가 일어나지 않을 것으로 보입니다(v1.16.1 소스 기준, 이 저장소에서 미검증).

**[N1](test-scenarios.md#n1)에서 일어난 일.** 노드 1대가 빠지자 Pod 1개가 사라지고 Job controller가 대체 Pod를 만들었습니다. 그 Pod를 놓을 자리가 없어 PodGroup은 `Unknown`(Running 7, `minMember` 8)이 됐습니다. Volcano는 `Unknown` PodGroup의 남은 Pod를 정리하지 않습니다. 공식 문서는 `Unknown`을 "ControllerManager가 Pod를 다시 시작할 때까지 기다리는 상태"로 설명합니다. 그런데 batch/v1 Job에는 Pod를 다시 시작해 줄 Volcano Job controller가 없습니다. 그래서 남은 7개가 GPU 56장을 쥔 채 계속 Running이었습니다.

**공정 분배([V4](test-scenarios.md#v4)).** capacity는 `deserved`를 넘는 남는 자원을 Queue끼리 비율로 나누는 설정이 없습니다(`weight`는 proportion 전용, 공식 문서 기준). 이 테스트에서는 C의 빈 16장이 모두 나중에 온 B로 갔습니다(A 32 / B 32).

## 6. 이 저장소의 설정

[manifests/volcano/values.yaml](../manifests/volcano/values.yaml)은 chart의 `custom.scheduler_config_override`로 스케줄러 설정을 통째로 바꿉니다. chart 기본값([volcano-scheduler.conf](https://github.com/volcano-sh/volcano/blob/v1.16.1/installer/helm/chart/volcano/config/volcano-scheduler.conf))과 비교하면 아래와 같습니다.

| 항목 | chart 기본값 | 이 저장소 | 이유 |
|---|---|---|---|
| `actions` | `enqueue, allocate, backfill` | `enqueue, allocate, preempt, reclaim, backfill` | 같은 Queue 우선순위 선점([V2](test-scenarios.md#v2))과 Queue 간 회수([V3](test-scenarios.md#v3))를 시험하려고 추가 |
| tier 1 | priority, gang(`enablePreemptable: false`), conformance | 같음 | - |
| tier 2 | overcommit, drf(`enablePreemptable: false`), predicates, **proportion**, nodeorder, binpack | drf(`enablePreemptable: false`), predicates, **capacity**, nodeorder, binpack | Queue `deserved`를 숫자로 주려고 proportion 대신 capacity. Kueue `nominalQuota`와 맞추기 위함. overcommit은 뺌 |
| schedule period | `1s` | 같음 | - |

> [!NOTE]
> **overcommit plugin**: enqueue 단계에서 "클러스터 전체 자원 × `overcommit-factor`(기본 1.2) − 사용량"보다 많은 PodGroup이 `Inqueue`로 들어가지 않게 막는 plugin입니다(v1.16.1 소스 기준). 이 저장소 설정에는 없으므로 enqueue는 capacity의 Queue 상한만 봅니다.

**binpack 설정([F1](test-scenarios.md#f1)).** [binpack plugin](https://volcano.sh/docs/scheduler/plugins/binpack/)의 기본 인자는 `binpack.weight: 1`, `binpack.cpu: 1`, `binpack.memory: 1`이고 extended resource는 없습니다. 같은 tier의 nodeorder는 `leastrequested.weight: 1`(요청이 적은 노드에 점수)로 분산합니다. 그래서 기본 설정에서는 GPU 1·2·4장짜리 Pod가 노드에 흩어져 8장 Job 2개가 하나도 못 들어갔습니다(❌). [values-binpack-gpu.yaml](../manifests/volcano/values-binpack-gpu.yaml)로 아래처럼 바꾸자 노드 2대가 통째로 비어 2/2 Running이 됐습니다(✅).

```yaml
- name: nodeorder
  arguments:
    leastrequested.weight: 0
    balancedresource.weight: 0
- name: binpack
  arguments:
    binpack.weight: 10
    binpack.resources: nvidia.com/gpu
    binpack.resources.nvidia.com/gpu: 10
```

**Kueue + Volcano 조합 설정**([manifests/kueue-volcano/volcano-values.yaml](../manifests/kueue-volcano/volcano-values.yaml)): `actions: "enqueue, allocate, backfill"`, plugin은 priority, gang, conformance, predicates, nodeorder, binpack입니다. preempt·reclaim과 capacity·proportion을 뺐고, 제한 없는 Queue `kueue-admitted` 하나만 씁니다. 쿼터·우선순위·선점은 Kueue가 Job 단위로 하고, Volcano는 Pod 단위 gang bind만 합니다([architecture.md 5장](architecture.md#5-kueue--volcano-조합)).

## 7. 테스트에서 확인한 동작

모두 [test-results.md](test-results.md#phase-2-1-volcano-v1161)에 있는 결과입니다.

| 동작 | 결과 | 테스트 |
|---|---|---|
| Pod 단위 gang으로 deadlock 방지 | 3번 모두 한 Job은 Pod 10개 전부 Running, 다른 Job은 0개. GPU를 붙잡고 노는 Pod 없음 ✅ | [V0](test-scenarios.md#v0) |
| 노드가 모자라면 bind하지 않음 | Pending 8, uncordon 30초 후 8개 한꺼번에 Running ✅ | [V5](test-scenarios.md#v5) |
| 같은 Queue 우선순위 선점 | `backoffLimit: 0`: low Job 2개가 Failed, 16장이 놂 ⚠️ / `backoffLimit: 6`: low 1개만 선점, team-a 32/32 ✅ | [V2](test-scenarios.md#v2) |
| Queue 간 빌려 쓰기와 회수 | A 64 → 48로 필요한 16장만 회수. evict가 Pod 단위라 A의 Job 2개에서 Pod 1개씩 빠짐 ✅ | [V3](test-scenarios.md#v3) |
| 공정 분배 | 최종 A 32 / B 32. C의 빈 16장이 모두 B로. 전환 중 GPU가 놂 ⚠️ | [V4](test-scenarios.md#v4) |
| 대기 중 Job의 우선순위 올리기 | PodGroup `priorityClassName` 변경이 유지되고 75초 안에 선점해 Running. 다만 Job 2개에서 Pod가 하나씩 evict되어 두 gang이 반쯤 남음 ⚠️ | [V9](test-scenarios.md#v9), [V11](test-scenarios.md#v11) |
| 노드 장애 | PodGroup `Unknown`(7/8). 남은 Pod 7개가 GPU 56장을 쥔 채 Running ⚠️ | [N1](test-scenarios.md#n1) |
| GPU 단편화 | 기본 binpack 0/2 Running ❌ / `binpack.resources: nvidia.com/gpu` + 분산 점수 0이면 2/2 ✅ | [F1](test-scenarios.md#f1) |
| 대규모 처리량(KWOK(Kubernetes WithOut Kubelet) 192노드, Job 2,000개) | 60초에 249개, 600초에 1,696개(+ Pod 기록 없는 279개) 전체 bind. p50/p90/p99(50·90·99번째 백분위수) 180/347/428초(Pod 기록 없는 Job 제외라 짧게 나옴) ✅ | [L5](test-scenarios.md#l5) |
| Kueue 쿼터와 실제 노드가 어긋날 때 | Kueue는 Admitted지만 Volcano가 하나도 bind하지 않음. GPU 낭비 없음 ✅ / Kueue 쿼터는 timeout까지 묶임 ⚠️ | [KV1](test-scenarios.md#kv1) |
| Kueue 밖 Pod와 경합 | 3회 모두 Pod 0개 bind, gang 유지 ✅ | [KV2](test-scenarios.md#kv2) |
| Kueue 선점 + Volcano bind | Kueue가 low를 suspend하자 PodGroup이 `Inqueue`(0/2)로 돌아감. Volcano는 선점하지 않음 ✅ | [KV3](test-scenarios.md#kv3) |
| Kueue TAS(Topology-Aware Scheduling) + Volcano bind | Kueue가 넣은 `kubernetes.io/hostname` nodeSelector를 Volcano가 지킴 ✅ | [KV4](test-scenarios.md#kv4) |

## 8. 확장 지점

| 방법 | 무엇을 바꿀 수 있나 | 비용 | 이 저장소 |
|---|---|---|---|
| 스케줄러 plugin 추가 | 모든 hook(`JobOrderFn`, `PreemptableFn`, `NodeOrderFn` …) | `pkg/scheduler/plugins/factory.go`에 등록하고 이미지를 다시 빌드. `--plugins-dir`로 `.so`를 읽는 기능도 있지만 공식 이미지는 이를 지원하지 않게 빌드됨 | 예제 코드만([custom-scheduling.md 4-1](custom-scheduling.md#4-1-volcano)) |
| `extender` plugin | 외부 HTTP(Hypertext Transfer Protocol) 서비스로 predicate, prioritize, preemptable, reclaimable, jobEnqueueable, jobReady 등을 위임. `JobOrderFn`은 없음 | 재빌드 없음. 대신 session마다 HTTP 호출 | 미검증(v1.16.1 소스 기준, [Extender 가이드](https://volcano.sh/docs/userguide/user_guide_how_to_use_extender/)) |
| PodGroup `priorityClassName` 변경 | 대기 중 Job의 우선순위. priority plugin이 PodGroup 우선순위로 Job을 정렬하고 선점 대상을 고르기 때문에 반영됨 | operator 하나(KAI처럼 되돌리는 controller가 없음) | [V9](test-scenarios.md#v9), [V11](test-scenarios.md#v11)(⚠️ 선점이 Pod 단위) |
| Volcano Job `policies` | Pod 이벤트(`PodEvicted`, `PodFailed` 등)에 Job 동작(`RestartJob`, `AbortJob` 등)을 연결 | 워크로드를 Volcano Job으로 바꿔야 함 | 미검증([Job policy 가이드](https://volcano.sh/docs/userguide/user_guide_how_to_use_job_policy/)) |

마감 시각을 `JobOrderFn`으로 정렬하는 plugin 예제는 [custom-scheduling.md 4-1](custom-scheduling.md#4-1-volcano)에 있습니다. tier 안에서 앞에 둔 plugin의 정렬이 먼저 적용되므로, `deadline`을 `priority` 앞에 두느냐 뒤에 두느냐로 마감과 우선순위 중 무엇이 앞서는지가 정해집니다.

## 9. 운영할 때 주의할 점

- **기본 설정에는 preempt·reclaim이 없습니다.** chart 기본값은 `enqueue, allocate, backfill`과 proportion입니다. 선점과 회수를 쓰려면 `actions`에 직접 넣어야 합니다. 공식 문서는 enqueue와 preempt/reclaim이 충돌할 수 있다고 적고 있습니다. enqueue가 Job을 `Inqueue`로 보내지 않으면 Pending Pod가 생기지 않아 preempt/reclaim이 동작하지 않을 수 있다는 내용입니다([Actions](https://volcano.sh/docs/scheduler/actions/), 공식 문서 기준). Volcano Job에 해당하는 이야기입니다. 이 저장소의 batch/v1 Job은 Pod가 먼저 만들어지므로 이 문제를 겪지 않았습니다.
- **capacity와 proportion을 같이 켜지 않습니다.** Queue `deserved`는 capacity만, `weight`는 proportion만 씁니다(공식 문서 기준).
- **선점·회수는 Pod 단위입니다.** gang이 반쯤 남아 GPU를 쥔 채 기다릴 수 있습니다([V3](test-scenarios.md#v3), [V9](test-scenarios.md#v9), [V11](test-scenarios.md#v11)). v1.16.1에는 Job 단위로 희생 대상을 고르는 `gangpreempt`·`gangreclaim` action이 들어 있습니다. 기존 `preempt`·`reclaim`과 같이 넣으면 안 됩니다(v1.16.1 소스와 설계 문서 기준, 이 저장소에서 미검증).
- **evict는 Pod 삭제입니다.** 스케줄러는 Pod에 `DisruptionTarget` condition을 붙인 뒤 Pod를 삭제합니다(v1.16.1 소스 기준). batch/v1 Job은 이것을 Pod 실패로 셉니다. 그래서 `backoffLimit: 0`이면 선점된 Job이 바로 Failed가 되고, 이 저장소에서는 상태가 꼬여 low Job 2개(32장)가 깨졌습니다. `backoffLimit: 6`에서는 Pod가 다시 만들어져 대기했습니다([V2](test-scenarios.md#v2)). `podFailurePolicy`로 `DisruptionTarget`을 무시하는 방법은 시험하지 않았습니다. Volcano Job의 `policies: [{event: PodEvicted, action: RestartJob}]`도 시험하지 않았습니다.
- **노드 장애를 gang 단위로 정리하지 않습니다.** PodGroup이 `Unknown`이 되어도 남은 Pod는 그대로 돕니다([N1](test-scenarios.md#n1)). 학습 프레임워크의 timeout이나 별도 controller가 정리해야 합니다.
- **GPU binpack은 직접 설정해야 합니다.** 기본 binpack 인자에 GPU가 없습니다([F1](test-scenarios.md#f1)).
- **규모.** KWOK 192노드, Job 2,000개에서 기본 resource로 10분 안에 99%(Pod 기록 없는 Job 포함)를 처리했습니다. KAI의 binder처럼 따로 resource를 올릴 필요는 없었습니다([L5](test-scenarios.md#l5)). 우선순위가 모두 같은 부하였으므로 선점이 많은 상황의 처리량은 재지 않았습니다.
- **Kueue와 같이 쓸 때.** Volcano의 preempt·reclaim과 capacity·proportion을 끄고 Queue를 하나만 둡니다. 둘 다 선점하면 서로 다른 판단으로 Pod를 내보낼 수 있기 때문입니다. 이렇게 두면 선점은 Kueue가 Job 단위로 하고([KV3](test-scenarios.md#kv3)), Volcano는 Kueue TAS의 nodeSelector를 지키며 bind합니다([KV4](test-scenarios.md#kv4)). 다만 TAS 없이 admit한 Job을 Volcano가 bind하지 못하면 Kueue 쿼터는 `waitForPodsReady` timeout까지 묶입니다([KV1](test-scenarios.md#kv1)).

## 참고자료

- Volcano 문서: [Architecture](https://volcano.sh/docs/home/architecture/), [Scheduler Introduction](https://volcano.sh/docs/scheduler/overview/), [Actions](https://volcano.sh/docs/scheduler/actions/), [PodGroup](https://volcano.sh/docs/concepts/podgroup/), [Queue](https://volcano.sh/docs/concepts/queue/), [Volcano Job](https://volcano.sh/docs/concepts/volcanojob/)
- Volcano plugin 문서: [gang](https://volcano.sh/docs/scheduler/plugins/gang/), [drf](https://volcano.sh/docs/scheduler/plugins/drf/), [proportion](https://volcano.sh/docs/scheduler/plugins/proportion/), [binpack](https://volcano.sh/docs/scheduler/plugins/binpack/), [Capacity Plugin User Guide](https://volcano.sh/docs/userguide/user_guide_how_to_use_capacity_plugin/), [Extender User Guide](https://volcano.sh/docs/userguide/user_guide_how_to_use_extender/), [Volcano Job Policy User Guide](https://volcano.sh/docs/userguide/user_guide_how_to_use_job_policy/), [Network Topology Aware Scheduling](https://volcano.sh/docs/keyfeatures/networktopologyaware/)
- 소스(v1.16.1): [scheduler actions](https://github.com/volcano-sh/volcano/tree/v1.16.1/pkg/scheduler/actions), [scheduler plugins](https://github.com/volcano-sh/volcano/tree/v1.16.1/pkg/scheduler/plugins), [chart 기본 스케줄러 설정](https://github.com/volcano-sh/volcano/blob/v1.16.1/installer/helm/chart/volcano/config/volcano-scheduler.conf), [Gang-Aware Eviction Design](https://github.com/volcano-sh/volcano/blob/v1.16.1/docs/design/gang-aware-eviction-design.md)
- Kubernetes: [Pod Priority and Preemption](https://kubernetes.io/docs/concepts/scheduling-eviction/pod-priority-preemption/), [Job](https://kubernetes.io/docs/concepts/workloads/controllers/job/)
- 이 저장소: [architecture.md](architecture.md), [concepts.md](concepts.md#gang-scheduling의-job-단위와-pod-단위), [custom-scheduling.md](custom-scheduling.md), [policy-support.md](policy-support.md), [test-results.md](test-results.md)
