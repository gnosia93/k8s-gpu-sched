# 스케줄러별 아키텍처

kube-scheduler, Kueue, Volcano, KAI Scheduler, Kueue + Volcano 조합이 Job 하나를 받아 Pod를 노드에 올리기까지 어떤 구성 요소를 거치는지 그렸습니다. 구성 요소 이름은 이 저장소 클러스터에 설치된 버전(Kueue v0.21.2, Volcano v1.16.1, KAI Scheduler v0.22.0)에서 `kubectl get deploy`, `kubectl get mutatingwebhookconfigurations/validatingwebhookconfigurations`로 확인했습니다.

> [!IMPORTANT]
> **스케줄러는 API 서버의 admission 호출 경로 안에서 스케줄링하지 않습니다.**
> - API 서버 요청 처리 순서는 인증 → 인가 → mutating admission → 스키마 검증 → validating admission → etcd 저장입니다. admission webhook은 이 중 admission 단계에서 **객체가 저장되기 전에 동기로 호출**됩니다. 하는 일은 기본값 넣기와 검증뿐입니다.
> - 스케줄링은 저장이 끝난 뒤 **별도 프로세스(controller)** 가 합니다. API 서버를 **watch**해서 대기 중인 Pod·Workload·PodGroup을 받고, 판단 결과를 다시 API로 씁니다. 결과는 Pod의 `binding` subresource, Workload `status.admission`, eviction 등입니다.
> - 그래서 스케줄러에 기능을 넣는 지점은 두 군데입니다. ① admission webhook·[ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/)(생성 시점의 기본값과 검증) ② 스케줄러 프로세스 안의 plugin이나 밖의 operator(스케줄링 판단). 자세한 내용은 [custom-scheduling.md](custom-scheduling.md)에 있습니다.

## 0. 공통: API 서버 요청 처리와 watch

```mermaid
flowchart LR
  U[kubectl / 학습 플랫폼] -->|"POST Job"| API
  subgraph API["kube-apiserver"]
    direction LR
    A1[인증·인가] --> A2["mutating admission<br/>(webhook: 기본값 주입)"] --> A3[스키마 검증] --> A4["validating admission<br/>(webhook, ValidatingAdmissionPolicy)"] --> A5[(etcd)]
  end
  A2 -. 동기 호출 .-> MW["mutating webhook<br/>Kueue: Job에 suspend=true<br/>KAI: Pod 변환"]
  A4 -. 동기 호출 .-> VW["validating webhook /<br/>ValidatingAdmissionPolicy<br/>Kueue, Volcano, KAI 객체 검증<br/>S7b: Kueue 밖 GPU Pod 거부"]
  A5 ==>|watch 이벤트| C["controller·스케줄러<br/>(API 서버 밖 프로세스)"]
  C ==>|"status 갱신, Pod 생성,<br/>pods/binding, eviction"| API
  API ==>|watch| K[kubelet] --> N[컨테이너 실행]
```

## 1. kube-scheduler (기본)

```mermaid
flowchart TB
  subgraph CP["control plane"]
    API[kube-apiserver]
    JC["kube-controller-manager<br/>Job controller"]
    subgraph KS["kube-scheduler"]
      direction LR
      Q["scheduling queue<br/>(QueueSort: PrioritySort)"] --> CY["scheduling cycle<br/>PreFilter → Filter → PostFilter(선점)<br/>→ PreScore → Score → Reserve → Permit"] --> BC["binding cycle<br/>PreBind → Bind → PostBind"]
    end
  end
  User -->|Job 생성| API
  API -->|watch Job| JC -->|Pod 생성| API
  API -->|"watch Pod(nodeName 없음)"| Q
  BC -->|pods/binding| API
  API -->|watch| KL[kubelet]
```

- 정렬과 판단 단위가 **Pod 하나**입니다. Pod 8개짜리 학습 Job도 Pod마다 따로 배치합니다. 일부만 자리를 잡으면 나머지를 기다리며 GPU를 붙잡을 수 있습니다(Phase 0 deadlock).
- 확장: Scheduling Framework의 extension point(위 단계 이름)에 Go plugin을 넣어 스케줄러를 다시 빌드합니다. 1.35에는 alpha로 Workload API와 `GangScheduling` plugin(PreEnqueue, Reserve, Permit)이 있습니다.

## 2. Kueue (+ kube-scheduler)

자세한 설명: [kueue-architecture.md](kueue-architecture.md)

```mermaid
flowchart TB
  User -->|"Job 생성<br/>label queue-name, priority-class"| API
  subgraph API["kube-apiserver"]
    MWH["mutating webhook mjob.kb.io<br/>→ spec.suspend=true"]
    VWH["validating webhook vjob.kb.io<br/>vworkload.kb.io"]
  end
  subgraph KUEUE["kueue-controller-manager (프로세스 하나)"]
    direction TB
    JR["Job reconciler(jobframework)<br/>Job → Workload 생성"]
    QM["queue manager<br/>LocalQueue → ClusterQueue 대기열<br/>(우선순위 → 생성 시각)"]
    SCH["scheduler<br/>flavor 배정 · 쿼터 · Cohort 빌려주기<br/>preemptor(선점) · Fair Sharing<br/>TAS(rack/block 배정)"]
    AC["AdmissionCheck controller<br/>(ProvisioningRequest, MultiKueue, 외부 controller)"]
    WPR["waitForPodsReady<br/>timeout이면 Workload evict"]
  end
  API -->|watch Job| JR -->|Workload 생성| API
  API -->|watch Workload| QM --> SCH
  SCH -->|"Workload status.admission<br/>(쿼터 예약, flavor, topology)"| API
  SCH -->|"선점 대상 Workload evict"| API
  AC -->|"status.admissionChecks Ready/Retry"| API
  JR -->|"Job unsuspend + nodeSelector 주입<br/>(TAS는 Pod scheduling gate로 노드 지정)"| API
  API -->|watch| JC["Job controller"] -->|Pod 생성| API
  API -->|watch Pod| KS["kube-scheduler<br/>(Pod 단위 배치)"] -->|pods/binding| API
  API -->|watch Pod 상태| WPR
```

- Kueue는 **Pod를 노드에 bind하지 않습니다.** Job을 멈춘 상태(`suspend`)로 받아 Workload를 만들고, Job 단위로 쿼터·우선순위·선점을 판단합니다. 통과하면 Job을 풉니다. 노드 배치는 kube-scheduler(또는 Volcano, KAI)가 합니다.
- 그래서 Kueue를 거치지 않고 만든 Pod는 Kueue가 모릅니다([S7](test-scenarios.md#s7) ❌). ValidatingAdmissionPolicy로 막아야 합니다([S7b](test-scenarios.md#s7b)).
- 확장: in-process plugin은 없습니다. 대신 Job label 변경(우선순위), AdmissionCheck(외부 controller가 admission 판정), alpha PreemptionConfig·`priorityBoost`를 씁니다.

## 3. Volcano

자세한 설명: [volcano-architecture.md](volcano-architecture.md)

```mermaid
flowchart TB
  User -->|"Job(schedulerName: volcano) + PodGroup<br/>또는 Volcano Job(batch.volcano.sh)"| API
  subgraph API["kube-apiserver"]
    VADM["volcano-admission(webhook)<br/>Volcano Job mutate/validate<br/>PodGroup, Queue, HyperNode validate"]
  end
  subgraph VC["volcano-controllers"]
    VJC["Volcano Job controller<br/>(Volcano Job → Pod, policies: RestartJob 등)"]
    PGC["PodGroup controller<br/>(PodGroup 없는 Pod에 PodGroup 생성)"]
    QC["Queue controller"]
  end
  subgraph VS["volcano-scheduler (주기적으로 session 실행)"]
    direction TB
    SNAP["cache snapshot<br/>Job(PodGroup)·Queue·Node"] --> ACT["actions(설정 순서)<br/>enqueue → allocate → preempt → reclaim → backfill"]
    ACT <--> PL["plugins (tier 순서)<br/>priority · gang · conformance<br/>drf · predicates · capacity · nodeorder · binpack<br/>(JobOrderFn, PreemptableFn, NodeOrderFn … hook)"]
  end
  API -->|watch| VJC & PGC & QC
  VJC & PGC -->|Pod / PodGroup 생성| API
  API -->|watch| SNAP
  ACT -->|"pods/binding, Pod evict,<br/>PodGroup status"| API
```

- 스케줄러가 **Job(PodGroup) 단위로 노드까지 직접 배치**합니다(gang). 쿼터는 Queue(`deserved`/`capability`)로 판단합니다.
- 기본 정책도 모두 plugin입니다. 확장은 plugin을 하나 더 넣는 방식입니다. 다만 공식 이미지에 `.so`를 꽂을 수 없어서 이미지를 다시 빌드합니다.
- 선점 시 evict가 Pod 단위라 gang이 반쯤 남을 수 있습니다([V2](test-scenarios.md#v2), [V9](test-scenarios.md#v9)).

## 4. KAI Scheduler

자세한 설명: [kai-architecture.md](kai-architecture.md)

```mermaid
flowchart TB
  User -->|"Job(schedulerName: kai-scheduler)<br/>label kai.scheduler/queue"| API
  subgraph API["kube-apiserver"]
    KADM["admission(webhook)<br/>Pod mutate/validate(GPU 공유 등)<br/>PodGroup·Queue·Topology validate"]
  end
  OP["kai-operator<br/>(Config CR kai-config로 아래 구성 요소 배포)"]
  PG["pod-grouper<br/>Job/Pod의 최상위 owner를 보고 PodGroup 생성<br/>(priorityClassName, minMember)"]
  subgraph KS["kai-scheduler-default (shard마다 하나)"]
    direction TB
    SNAP["snapshot<br/>PodGroup·Queue·Node·GPU"] --> ACT["actions<br/>allocate → consolidation → reclaim → preempt → stalegangeviction"]
    ACT <--> PL["plugins (priority 큰 순)<br/>predicates · proportion · priority · elastic<br/>minruntime · topology · gpupack/gpuspread …"]
  end
  BD["binder<br/>BindRequest를 받아 실제 bind<br/>(GPU 공유 reservation Pod, DRA)"]
  PGC["podgroup-controller · queue-controller<br/>(status 집계)"]
  API -->|watch Pod| PG -->|PodGroup 생성| API
  API -->|watch| SNAP
  ACT -->|"BindRequest CR, Pod evict"| API
  API -->|watch BindRequest| BD -->|pods/binding| API
  API -->|watch| PGC -->|status| API
  OP -.-> PG & KS & BD & PGC
```

- 스케줄러가 판단하고 **실제 bind는 binder가 따로** 합니다. 대규모 테스트([L5](test-scenarios.md#l5))에서 binder 기본 메모리 limit(200Mi)이 모자라 OOMKilled가 났던 이유가 이 구조입니다.
- PodGroup은 pod-grouper가 Job에서 만듭니다. 그래서 PodGroup을 직접 고쳐도 pod-grouper가 되돌립니다([K9](test-scenarios.md#k9)). 우선순위를 바꾸려면 Job을 다시 만들어야 합니다([K11](test-scenarios.md#k11)).
- 확장: plugin 구조는 Volcano와 같습니다(kube-batch 계열). 외부 plugin을 꽂을 방법이 없어 fork하거나 직접 빌드해야 합니다.

## 5. Kueue + Volcano 조합

```mermaid
flowchart TB
  User -->|"Job: queue-name + schedulerName: volcano"| API
  subgraph API["kube-apiserver"]
    MWH["Kueue webhook: suspend=true"]
    VAP["ValidatingAdmissionPolicy<br/>Kueue 밖 GPU Pod 거부(S7b)"]
  end
  subgraph KUEUE["kueue-controller-manager"]
    SCH["Job 단위 쿼터 · 우선순위 · 선점<br/>Cohort 빌려주기 · Fair Sharing · TAS"]
  end
  subgraph VOL["Volcano"]
    PGC["volcano-controllers<br/>PodGroup 생성"]
    VS["volcano-scheduler<br/>gang 배치 · binpack · 노드 점수"]
  end
  API -->|watch Job/Workload| SCH
  SCH -->|"admit → Job unsuspend<br/>(TAS면 노드 지정)"| API
  SCH -->|선점: Workload evict| API
  API -->|watch| JC[Job controller] -->|Pod 생성| API
  API -->|watch Pod| PGC -->|PodGroup| API
  API -->|watch| VS -->|"pods/binding (gang)"| API
```

- **역할이 나뉩니다.** "누가 먼저, 얼마나"는 Kueue가 Job 단위로 결정합니다. "어느 노드에, 한꺼번에"는 Volcano가 결정합니다.
- 선점은 Kueue가 Workload 단위로 합니다([KV3](test-scenarios.md#kv3) ✅). 그래서 Volcano 단독에서 보이는 Pod 단위 evict 문제가 없습니다.
- 한계: Kueue가 TAS 없이 admit하면 실제 노드 용량은 보지 못합니다. 노드가 모자라면 Volcano가 bind하지 않고 기다리고, 그동안 Kueue 쿼터는 timeout까지 잡혀 있습니다([KV1](test-scenarios.md#kv1)).
- 우선순위 확장은 Kueue 방식(label 변경 operator)을 그대로 씁니다. 배치 규칙만 Volcano plugin으로 넣습니다.

## 6. 한눈에 비교

| | kube-scheduler | Kueue (+ kube-scheduler) | Volcano | KAI Scheduler | Kueue + Volcano |
|---|---|---|---|---|---|
| 판단 단위([Job 단위와 Pod 단위](concepts.md#gang-scheduling의-job-단위와-pod-단위)) | Pod | Job(Workload). 배치는 Pod 단위 | Job(PodGroup) | Job(PodGroup) | 쿼터: Job, 배치: Job(PodGroup) |
| 누가 bind | kube-scheduler | kube-scheduler | volcano-scheduler | **binder**(스케줄러는 BindRequest만 작성) | volcano-scheduler |
| admission webhook 역할 | (없음) | Job에 `suspend` 주입, Kueue 객체 검증 | Volcano Job 기본값·검증, PodGroup·Queue 검증 | Pod 변환·검증, PodGroup·Queue·Topology 검증 | 둘 다 + ValidatingAdmissionPolicy로 우회 Pod 차단 |
| 쿼터·대기열 | ❌ | ClusterQueue·Cohort | Queue | Queue(계층) | Kueue |
| 정책 확장 지점 | Scheduling Framework plugin(재빌드) | API 수준: label, AdmissionCheck, PreemptionConfig | 스케줄러 plugin(재빌드) | 스케줄러 plugin(fork) | 정렬·선점: Kueue API / 배치: Volcano plugin |
