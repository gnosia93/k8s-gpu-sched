# Kueue 아키텍처

[← README](../README.md) · [스케줄러별 아키텍처 비교](architecture.md)

[Kueue](https://kueue.sigs.k8s.io/docs/overview/)는 여러 팀이 GPU(Graphics Processing Unit)를 나눠 쓸 때 **어떤 Job을 언제 시작할지**를 쿼터와 우선순위로 정하는 Kubernetes SIG(Special Interest Group) Scheduling의 Job 큐잉 controller입니다. Pod를 노드에 bind하는 스케줄러가 아니라 그 앞에 있는 **admission·쿼터 계층**입니다. Job을 멈춘 상태(`suspend`)로 받아 Job 단위로 판단하고, 통과한 Job만 풀어 줍니다. 노드 배치는 kube-scheduler(또는 Volcano, KAI Scheduler)가 합니다. 이 문서는 이 저장소에서 쓴 **Kueue v0.21.2** 기준입니다. 전체 흐름 그림은 [architecture.md의 2장](architecture.md#2-kueue--kube-scheduler)에 있고, 이 문서는 그 안을 더 자세히 봅니다.

> [!NOTE]
> **admission**: Kueue가 Workload를 실행해도 된다고 허락하는 단계입니다. 공식 용어집은 두 단계로 나눕니다. 먼저 쿼터를 잡는 **Quota Reservation**을 하고, 그다음 AdmissionCheck가 모두 `Ready`가 되면 **Admission**입니다([Admission](https://kueue.sigs.k8s.io/docs/concepts/admission/)). API(Application Programming Interface) 서버의 admission webhook과는 다른 개념입니다.

## 1. 구성 요소

Kueue는 Deployment 하나(`kueue-controller-manager`, `kueue-system` namespace)로 돕니다. 아래 기능은 모두 이 프로세스 **안에** 있습니다. Helm chart 기본값은 replica 1개이고, leader election이 켜져 있습니다(`leaderElection.leaderElect: true`).

| 구성 요소 | 소스 위치(v0.21.2) | 하는 일 |
|---|---|---|
| webhook server(포트 9443) | `pkg/webhooks`, 각 integration의 webhook | Job 생성 시 `spec.suspend=true`를 넣고(`mjob.kb.io`), Job·Workload·ClusterQueue 등을 검증합니다(`vjob.kb.io`, `vworkload.kb.io` …). 이름은 이 클러스터에서 `kubectl get mutatingwebhookconfigurations`로 확인했습니다 |
| Job reconciler([jobframework](https://kueue.sigs.k8s.io/docs/tasks/dev/integrate_a_custom_job/)) | `pkg/controller/jobframework`, `pkg/controller/jobs/*` | integration마다 하나씩 있습니다(batch/job, pod, jobset, kubeflow, ray, leaderworkerset 등). Job을 보고 Workload를 만들고, admit되면 Job을 풀고, evict되면 다시 `suspend`합니다 |
| core controller | `pkg/controller/core` | ClusterQueue, LocalQueue, Cohort, ResourceFlavor, Workload, AdmissionCheck, PreemptionConfig·PreemptionLimit(alpha) 상태를 관리합니다. `waitForPodsReady` timeout 판정도 Workload controller가 합니다 |
| queue manager | `pkg/cache/queue` | Pending Workload를 ClusterQueue별 대기열(heap)에 넣고, 스케줄러에 **ClusterQueue마다 맨 앞 Workload(head)** 를 넘깁니다 |
| scheduler cache | `pkg/cache/scheduler` | ClusterQueue·Cohort의 쿼터와 사용량을 메모리에 들고 있다가 스케줄링 사이클마다 snapshot을 만듭니다. Fair Sharing의 share 값도 여기서 계산합니다 |
| scheduler | `pkg/scheduler`, `flavorassigner`, `preemption` | flavor 배정, 쿼터 확인, 선점 대상 선택, admission을 합니다. kube-scheduler와는 별개의 Kueue 내부 루프입니다 |
| TAS controller | `pkg/controller/tas` | TAS(Topology-Aware Scheduling)용입니다. `tas-topology-ungater`가 Pod의 scheduling gate를 풀면서 nodeSelector를 넣고, `tas-node-controller`·`tas-pod-usage-controller`가 노드와 Pod 사용량을 추적합니다 |
| AdmissionCheck controller | `pkg/controller/admissionchecks/*` | 내장 controller는 ProvisioningRequest(클러스터에 ProvisioningRequest API가 있을 때만 켜짐), MultiKueue입니다. 외부 controller도 같은 API로 붙습니다 |
| visibility server | `pkg/visibility` | Pending Workload 순서를 조회하는 API를 제공합니다([pending workloads on demand](https://kueue.sigs.k8s.io/docs/tasks/manage/monitor_pending_workloads/pending_workloads_on_demand/)). feature gate `VisibilityOnDemand`(beta, 기본 켜짐) |
| 인증서 관리 | `pkg/util/cert` | webhook·visibility 인증서를 내부에서 만들고 회전합니다(chart `enableCertManager: false`일 때) |
| metrics endpoint(포트 8443) | `pkg/metrics` | Prometheus metric을 노출합니다. 이 저장소는 `enablePrometheus: false`라 수집하지 않았습니다 |

> [!NOTE]
> **in-process plugin이 없습니다.** kube-scheduler의 Scheduling Framework나 Volcano·KAI의 plugin처럼 스케줄러 안에 코드를 끼우는 인터페이스가 Kueue에는 없습니다. 확장은 모두 API 객체와 외부 controller로 합니다([8장](#8-확장-지점)).

## 2. API 객체(CRD)

CRD(CustomResourceDefinition)는 모두 API group `kueue.x-k8s.io`입니다. 이 저장소는 `v1beta2`를 썼고, alpha 객체만 `v1alpha1`입니다([v1beta2 API reference](https://kueue.sigs.k8s.io/docs/reference/kueue.v1beta2/)).

| 객체 | apiVersion | 범위 | 역할 | 이 저장소 |
|---|---|---|---|---|
| [ResourceFlavor](https://kueue.sigs.k8s.io/docs/concepts/resource_flavor/) | v1beta2 | cluster | 노드 묶음 하나(GPU 종류 등). `nodeLabels`, `nodeTaints`, `tolerations`, `topologyName` | `fake-gpu`(TAS), `fake-gpu-notas` |
| [ClusterQueue](https://kueue.sigs.k8s.io/docs/concepts/cluster_queue/) | v1beta2 | cluster | flavor별 쿼터(`resourceGroups`), `cohortName`, `queueingStrategy`, `preemption`, `fairSharing`, `admissionChecksStrategy` | `cq-team-a/b/c`, `cq-notas` |
| [LocalQueue](https://kueue.sigs.k8s.io/docs/concepts/local_queue/) | v1beta2 | namespace | 사용자가 Job label `kueue.x-k8s.io/queue-name`으로 가리키는 큐. `spec.clusterQueue` 하나를 가리킴 | `lq-team-a/b/c`, `lq-notas` |
| [Cohort](https://kueue.sigs.k8s.io/docs/concepts/cohort/) | v1beta2 | cluster | 쿼터를 빌려주고 빌려 오는 ClusterQueue 묶음. 객체를 만들지 않아도 `cohortName`만으로 생김. `parentName`으로 계층을 만들 수 있음 | `gpu-pool`(객체 없이 이름만) |
| [Workload](https://kueue.sigs.k8s.io/docs/concepts/workload/) | v1beta2 | namespace | admission 단위. Job reconciler가 Job마다 만듦. `podSets`, `queueName`, `priority`, `active` | 자동 생성 |
| [WorkloadPriorityClass](https://kueue.sigs.k8s.io/docs/concepts/workload_priority_class/) | v1beta2 | cluster | 큐 순서와 선점에만 쓰는 우선순위. Pod priority와 분리됨 | `high` 1000, `normal` 500, `low` 100 |
| [AdmissionCheck](https://kueue.sigs.k8s.io/docs/concepts/admission_check/) | v1beta2 | cluster | 쿼터를 잡은 뒤 추가로 통과해야 하는 검사. `controllerName`, `parameters` | 안 씀 |
| [Topology](https://kueue.sigs.k8s.io/docs/concepts/topology/) | v1beta2 | cluster | 노드 label로 만든 계층(block → rack → hostname) | `fake-gpu-topology` |
| [ProvisioningRequestConfig](https://kueue.sigs.k8s.io/docs/concepts/admission_check/provisioning_request/) | v1beta2 | cluster | ProvisioningRequest AdmissionCheck의 설정 | 안 씀 |
| [MultiKueueConfig, MultiKueueCluster](https://kueue.sigs.k8s.io/docs/concepts/multikueue/) | v1beta2 | cluster | 여러 클러스터로 Workload를 보내는 MultiKueue 설정 | 안 씀 |
| [PreemptionConfig](https://kueue.sigs.k8s.io/docs/concepts/preemption/configurable_preemption/) | v1alpha1 | cluster | 선점 규칙(후보 조건, 실행 시간 등). ClusterQueue annotation `kueue.x-k8s.io/preemption-config-name`으로 연결 | `min-exec-120s`([S10a](test-scenarios.md#s10a)) |
| PreemptionLimit | v1alpha1 | cluster | PreemptionConfig로 생긴 선점의 횟수 제한(`limit`, `windowSeconds`) | `one-per-5min`([S10b](test-scenarios.md#s10b)) |

v1alpha1에는 이 밖에 CapacityBufferConfig, CapacityProvider, DynamicQuotaOrchestrator, MultiKueueCapacityProviderConfig도 있습니다(이 저장소에서 미사용).

```mermaid
flowchart LR
  Job["Job<br/>label queue-name,<br/>priority-class"] -->|ownerReference| WL[Workload]
  WL -->|spec.queueName| LQ[LocalQueue]
  WL -->|spec.priorityClassRef| WPC[WorkloadPriorityClass]
  LQ -->|spec.clusterQueue| CQ[ClusterQueue]
  CQ -->|spec.cohortName| CO[Cohort]
  CO -.->|spec.parentName| CO2["상위 Cohort"]
  CQ -->|"resourceGroups[].flavors[].name"| RF[ResourceFlavor]
  RF -->|spec.topologyName| TP[Topology]
  CQ -->|admissionChecksStrategy| AC[AdmissionCheck]
  AC -->|spec.parameters| PRC["ProvisioningRequestConfig<br/>또는 MultiKueueConfig"]
  PRC -.->|spec.clusters| MKC[MultiKueueCluster]
  CQ -.->|"annotation<br/>preemption-config-name"| PC["PreemptionConfig<br/>(v1alpha1)"]
  PL["PreemptionLimit<br/>(v1alpha1)"] -.->|configSelector| PC
```

## 3. Job 하나가 실행되기까지

```mermaid
sequenceDiagram
  autonumber
  participant U as 사용자
  participant API as kube-apiserver
  participant JR as Job reconciler
  participant QM as queue manager
  participant S as Kueue scheduler
  participant JC as Job controller
  participant KS as kube-scheduler
  U->>API: Job 생성 (label queue-name)
  API->>JR: mjob.kb.io 호출
  JR-->>API: spec.suspend=true
  API-->>JR: watch Job
  JR->>API: Workload 생성
  API-->>QM: watch Workload
  QM->>S: ClusterQueue별 head
  S->>S: flavor 배정, 쿼터 확인, 필요하면 선점
  S->>API: status.admission 기록 (QuotaReserved, Admitted)
  API-->>JR: watch Workload
  JR->>API: Job unsuspend + nodeSelector, tolerations, label 주입
  API-->>JC: watch Job
  JC->>API: Pod 생성
  Note over API: TAS면 Pod에 scheduling gate,<br/>ungater가 nodeSelector 넣고 gate 제거
  API-->>KS: watch Pod
  KS->>API: pods/binding
  API-->>JR: Pod 상태
  Note over JR,API: timeout 안에 PodsReady가 안 되면<br/>Workload evict, Job 다시 suspend
```

1. 사용자가 label `kueue.x-k8s.io/queue-name`을 붙여 Job을 만듭니다. API 서버가 mutating webhook `mjob.kb.io`를 호출하고, Kueue가 `spec.suspend=true`를 넣습니다. 그래서 Job controller는 아직 Pod를 만들지 않습니다.
2. Job reconciler가 Job을 보고 같은 namespace에 Workload를 만듭니다. Pod template마다 `podSets`(Pod 수 × 요청량)가 들어가고, 우선순위는 label `kueue.x-k8s.io/priority-class`의 WorkloadPriorityClass에서 옵니다.
3. queue manager가 Workload를 LocalQueue가 가리키는 ClusterQueue 대기열에 넣습니다.
4. Kueue scheduler가 사이클마다 ClusterQueue별 head를 받아 flavor를 배정하고 쿼터를 확인합니다. 자리가 없으면 선점 대상을 고릅니다([4장](#4-스케줄링-사이클-내부)).
5. 들어가면 Workload `status.admission`에 ClusterQueue와 PodSet별 flavor(TAS면 `topologyAssignment`도)를 쓰고 condition `QuotaReserved`를 겁니다. AdmissionCheck가 없거나 모두 `Ready`면 `Admitted`가 됩니다.
6. Job reconciler가 Job을 풉니다(`suspend=false`). 이때 Pod template에 ResourceFlavor의 `nodeLabels`(nodeSelector)와 `tolerations`, label `kueue.x-k8s.io/cluster-queue-name`을 넣습니다. 이 label은 [S7b](test-scenarios.md#s7b)의 ValidatingAdmissionPolicy가 검사하는 label입니다.
7. Job controller가 Pod를 만듭니다. TAS flavor라면 Pod에 scheduling gate `kueue.x-k8s.io/topology`가 있어서 아직 스케줄링되지 않습니다. `tas-topology-ungater`가 배정된 노드의 `kubernetes.io/hostname` nodeSelector를 Pod마다 넣고 gate를 지웁니다.
8. kube-scheduler가 Pod를 **하나씩** bind합니다. Kueue는 bind하지 않습니다.
9. Pod가 모두 Ready가 되면 Workload condition `PodsReady=True`가 됩니다. `waitForPodsReady.timeout` 안에 되지 않으면 Workload를 evict하고(`PodsReadyTimeout`), Job을 다시 `suspend`해서 Pod를 지운 뒤 backoff 후 다시 대기열에 넣습니다([S5c](test-scenarios.md#s5c)).

> [!NOTE]
> **scheduling gate**: Pod `spec.schedulingGates`에 이름이 남아 있는 동안 kube-scheduler가 그 Pod를 스케줄링하지 않는 Kubernetes 기능입니다([Pod Scheduling Readiness](https://kubernetes.io/docs/concepts/scheduling-eviction/pod-scheduling-readiness/)).

## 4. 스케줄링 사이클 내부

Kueue scheduler의 한 사이클은 다음 순서입니다(`pkg/scheduler/scheduler.go`의 `schedule()`). ① ClusterQueue마다 head를 꺼냅니다. ② cache snapshot을 만듭니다. ③ head마다 flavor와 빌림 여부를 계산합니다(nominate). ④ 순서를 정합니다. ⑤ 차례로 admit하거나 선점합니다. 빌려야 하는 Workload는 **사이클 하나에 Cohort당 하나만** admit합니다. ⑥ admit되지 못한 head를 다시 넣습니다.

### 4-1. 대기열

- ClusterQueue `queueingStrategy`([Queueing strategy](https://kueue.sigs.k8s.io/docs/concepts/cluster_queue/#queueing-strategy))가 순서를 정합니다. 두 방식 모두 우선순위 → `creationTimestamp` 순으로 정렬합니다.
  - `StrictFIFO`: 앞 Workload가 못 들어가면 뒤 Workload도 막힙니다.
  - `BestEffortFIFO`(기본값, 이 저장소): 앞 Workload가 못 들어가면 inadmissible로 빼 두고 뒤 Workload를 봅니다. inadmissible Workload는 Workload 종료, ClusterQueue 변경 같은 이벤트가 생긴 뒤 `inadmissibleWorkloadRequeuer.batchPeriod`(기본 1s)가 지나면 대기열로 돌아옵니다([Optimize Scheduler Parameters](https://kueue.sigs.k8s.io/docs/tasks/manage/optimize_scheduler_parameters/)).
- ClusterQueue 사이(같은 Cohort) 순서는 Fair Sharing을 끄면 ① 이미 쿼터를 잡고 두 번째 단계를 기다리는 Workload ② 빌리지 않아도 되는 Workload ③ 높은 우선순위(`PrioritySortingWithinCohort`, 기본 켜짐) ④ 먼저 온 Workload입니다(코드 주석 기준). Fair Sharing을 켜면 share 값이 낮은 쪽이 먼저입니다([4-5](#4-5-fair-sharing)).

> [!NOTE]
> **FIFO(First In, First Out)**: 먼저 들어온 것을 먼저 처리하는 순서입니다.

### 4-2. flavor 배정

ClusterQueue `resourceGroups[].flavors` 목록을 **위에서부터** 봅니다. `coveredResources`를 한 resource group으로 묶으면(이 저장소는 `cpu`, `memory`, `nvidia.com/gpu`) 세 resource가 같은 flavor로 배정됩니다. Workload의 nodeSelector·toleration이 flavor의 `nodeLabels`·`nodeTaints`와 맞지 않으면 그 flavor는 건너뜁니다. 빌리거나 선점해야만 들어가는 flavor를 만났을 때 다음 flavor를 더 볼지는 `flavorFungibility.whenCanBorrow`(기본 `MayStopSearch`), `whenCanPreempt`(기본 `TryNextFlavor`)가 정합니다. 이 저장소는 GPU flavor가 하나라 이 부분은 검증하지 않았습니다.

### 4-3. 쿼터 확인

PodSet 요청량(요청 × `count`)의 합을 flavor·resource마다 다음 값과 비교합니다([Flavors and borrowing semantics](https://kueue.sigs.k8s.io/docs/concepts/cluster_queue/#flavors-and-borrowing-semantics)).

| 값 | 뜻 |
|---|---|
| `nominalQuota` | 이 ClusterQueue가 보장받는 양 |
| `borrowingLimit` | Cohort에서 더 빌릴 수 있는 최대량. 비우면 Cohort 안 다른 ClusterQueue의 쿼터만큼 빌릴 수 있음 |
| `lendingLimit` | 내가 안 쓸 때 남에게 빌려줄 수 있는 최대량. 비우면 전부 빌려줌 |
| Cohort `nominalQuota` | ClusterQueue 쿼터와 **별도로** Cohort에 두는 공용 쿼터(공식 문서 기준, 이 저장소에서 미검증) |

`nominalQuota` 안이면 그냥 들어가고, `nominalQuota`를 넘지만 Cohort에 빈 쿼터가 있고 `borrowingLimit` 안이면 **빌려서(borrowing)** 들어갑니다. 쿼터는 숫자만 봅니다. 실제 노드에 빈 GPU가 있는지는 TAS가 없으면 보지 않습니다([S5c](test-scenarios.md#s5c), [concepts.md](concepts.md#kueue의-한계)).

### 4-4. 선점

[Preemption](https://kueue.sigs.k8s.io/docs/concepts/preemption/)은 ClusterQueue `spec.preemption` 세 필드로 켭니다.

| 필드 | 값 | 뜻 |
|---|---|---|
| `withinClusterQueue` | `Never`(기본) / `LowerPriority` / `LowerOrNewerEqualPriority` | 같은 ClusterQueue 안에서 우선순위가 낮은 Workload를 선점 |
| `reclaimWithinCohort` | `Never`(기본) / `LowerPriority` / `Any` | 내가 `nominalQuota` 안으로 들어가는 경우, Cohort에서 **빌려 쓰고 있는** 다른 ClusterQueue의 Workload를 선점(회수) |
| `borrowWithinCohort` | `policy`, `maxPriorityThreshold` | 나도 빌려야 하는 경우에도 다른 ClusterQueue의 낮은 우선순위 Workload를 선점. Classic Preemption에서만 쓰고 **Fair Sharing과는 같이 쓰지 않음** |

Classic Preemption은 후보를 ① 빌려 쓰는 ClusterQueue의 Workload ② 우선순위가 낮은 Workload ③ 가장 최근에 admit된 Workload 순으로 정렬합니다. 그다음 들어갈 때까지 앞에서부터 고르고, **거꾸로 돌면서 빼도 들어가는 대상은 다시 뺍니다.** 그래서 필요한 최소 개수만 선점합니다. 선점은 Pod를 하나씩 evict하지 않습니다. **Workload 전체를 evict**하고 Job을 `suspend`합니다([S2](test-scenarios.md#s2), [S3](test-scenarios.md#s3)). 선점된 Workload에는 condition `Evicted`(reason `Preempted`)와 `Preempted`(reason `InClusterQueue`, `InCohortReclamation`, `InCohortFairSharing` 등)가 붙습니다.

### 4-5. Fair Sharing

Kueue Configuration에 `fairSharing` 항목을 두면 켜집니다([Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/preemption/#fair-sharing)). ClusterQueue마다 share 값을 계산합니다.

> [!NOTE]
> **DRS(Dominant Resource Share)**: resource마다 "`nominalQuota`를 넘겨 빌린 양 ÷ Cohort가 빌려줄 수 있는 양(lendable) × 1000"을 구하고, 그중 가장 큰 값(dominant resource)을 고릅니다. 이 값을 ClusterQueue `spec.fairSharing.weight`로 나눈 것이 `status.fairSharing.weightedShare`입니다. 쿼터 안에서만 쓰면 0입니다(`pkg/cache/scheduler/fair_sharing.go`).

- **admission 순서**: share가 낮은 ClusterQueue의 Workload를 먼저 봅니다. 비교에는 그 Workload를 admit했다고 가정한 share를 씁니다.
- **선점**: share가 가장 높은 ClusterQueue에서 대상을 고릅니다. `preemptionStrategies`가 조건을 정합니다.
  - `LessThanOrEqualToFinalShare`: (선점하는 쪽의 admit 후 share) ≤ (선점당하는 쪽의 그 Workload를 뺀 share)일 때만 선점합니다.
  - `LessThanInitialShare`: (선점하는 쪽의 admit 후 share) < (선점당하는 쪽의 지금 share)일 때만 선점합니다.
  - 두 개를 적으면 첫 번째로 더 고를 대상이 없을 때 두 번째를 씁니다. 공식 문서는 이 규칙 때문에 두 Workload가 서로를 번갈아 선점하는 일이 없다는 증명을 싣고 있습니다.
- 계층 Cohort에서는 ClusterQueue 대신 AlmostLCA(Almost Lowest Common Ancestor) 노드끼리 share를 비교합니다(공식 문서 기준, 이 저장소에서 미검증).
- 과거 사용량으로 순서를 정하는 [Admission Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/admission_fair_sharing/)은 별도 기능입니다(이 저장소에서 미검증).

### 4-6. TAS(Topology-Aware Scheduling)

ResourceFlavor에 `topologyName`을 넣으면 그 flavor는 [TAS](https://kueue.sigs.k8s.io/docs/concepts/topology_aware_scheduling/) flavor가 됩니다(feature gate `TopologyAwareScheduling`, beta, 기본 켜짐).

1. **용량 계산**: Topology 도메인(rack 등)마다 빈 용량을 구합니다. `Ready`이고 cordon되지 않은 노드의 `allocatable`에서 다른 TAS Workload 예약분과 TAS가 아닌 Pod(DaemonSet 등) 사용량을 뺍니다.
2. **배치 계산**: Pod annotation `kueue.x-k8s.io/podset-required-topology`(그 level 하나에 다 들어가야 함), `podset-preferred-topology`(되도록 그 level 안, 안 되면 가까운 곳에 나눔)를 보고 도메인을 고릅니다. 두 annotation은 `BestFit`을 씁니다. annotation이 없으면 가장 낮은 level(여기서는 hostname)에 `LeastFreeCapacity`로 배치합니다. [F1](test-scenarios.md#f1)에서 TAS flavor만 GPU를 노드 2대에 모아 비운 결과와 맞습니다.
3. **결과 기록**: Workload `status.admission.podSetAssignments[].topologyAssignment`에 노드별 Pod 수를 씁니다. 다 놓을 수 없으면 admit하지 않습니다(`TopologyPlacementFailed`, [S5b](test-scenarios.md#s5b), [S6](test-scenarios.md#s6)).
4. **배치 강제**: 3장 7번의 scheduling gate와 nodeSelector로 kube-scheduler가 그 노드에만 bind하게 합니다.
5. **노드 장애**: 실행 중 노드가 빠지면 대체 노드를 찾고, 없으면 Workload를 evict합니다(`TASFailedNodeReplacement`, `TASFailedNodeReplacementFailFast`, 둘 다 beta 기본 켜짐). [S8](test-scenarios.md#s8)은 대체 자리가 없어서 `NodeFailures`로 evict되었습니다.

TAS는 admission 시점의 노드 상태만 봅니다. 그래서 admission과 bind 사이에 Kueue 밖 Pod가 노드를 가져가는 것은 막지 못합니다([S7](test-scenarios.md#s7)).

### 4-7. waitForPodsReady

[waitForPodsReady](https://kueue.sigs.k8s.io/docs/tasks/manage/setup_wait_for_pods_ready/)는 Kueue가 제공하는 시간 기반 all-or-nothing입니다. v0.19부터는 설정이 없어도 기본값(`timeout` 30분)으로 켜져 있습니다.

| 필드 | 뜻(공식 문서) |
|---|---|
| `timeout` | **admission 시점부터** Pod가 모두 Ready가 될 때까지 기다리는 시간. 넘으면 evict(`PodsReadyTimeout`) 후 재대기. 기본 30분 |
| `recoveryTimeout` | 한 번 Ready였다가 Pod 하나가 빠졌을 때 회복을 기다리는 시간. 기본값은 `timeout`과 같음 |
| `blockAdmission` | 켜면 앞 Workload가 Ready가 될 때까지 다음 admission을 막음 |
| `requeuingStrategy` | `timestamp`(`Eviction`이면 evict 시각으로 줄을 다시 섬, `Creation`이면 원래 자리), `backoffBaseSeconds`(기본 60), `backoffMaxSeconds`(기본 3600), `backoffLimitCount`(비우면 무한 재시도, 넘으면 `spec.active=false`) |
| `unscheduledTimeout` | alpha(`WaitForPodsReadyUnscheduledTimeout`). Pod가 스케줄링되지 못한 상태만 따로 더 짧게 끊음(이 저장소에서 미검증) |

## 5. 쿼터·공정 분배·선점이 실제로 어떻게 계산되나

이 저장소의 Cohort `gpu-pool`은 ClusterQueue 3개로 되어 있습니다. GPU `nominalQuota`는 team-a 32, team-b 16, team-c 16이고 합계 64입니다. `borrowingLimit`, `lendingLimit`은 없으므로 Cohort가 빌려줄 수 있는 GPU(lendable)는 64장입니다. Pod는 CPU(Central Processing Unit) 10m만 요청하므로 dominant resource는 GPU입니다. 아래 숫자는 [S1](test-scenarios.md#s1)~[S4](test-scenarios.md#s4) 로그의 `GPU_USED`, `GPU_BORROWED`, `weightedShare` 값입니다.

| 상황 | team-a | team-b | team-c | Kueue가 한 계산 |
|---|---|---|---|---|
| [S1](test-scenarios.md#s1) 세 팀이 쿼터의 2배를 제출 | 32 | 16 | 16 | 모두 `nominalQuota`를 채워서 Cohort에 빈 쿼터가 없음 → 나머지는 `WaitingForQuota` |
| [S2](test-scenarios.md#s2) A가 low 2개(32)로 꽉 찬 뒤 high(16) 제출 | 32 | 16 | 16 | 빌릴 곳이 없음 → `withinClusterQueue: LowerPriority`로 low 하나 선점(`InClusterQueue`). B, C는 그대로 |
| [S3](test-scenarios.md#s3) B, C가 비어 A가 16장 Job 4개 제출 | 64(빌림 32) | 0 | 0 | 32 + B·C의 빈 쿼터 32. `borrowingLimit`이 없어서 허용 |
| [S3](test-scenarios.md#s3) 이어서 B가 16장 제출 | 48(빌림 16) | 16 | 0 | B는 0 + 16 ≤ 16(쿼터 안) → `reclaimWithinCohort: Any`로 빌려 쓰는 A에서 회수. 후보 중 가장 최근 admit된 a-4가 선점됨(`InCohortReclamation`) |

[S4](test-scenarios.md#s4)는 Fair Sharing 계산이 보입니다. C가 비어 있고, A가 8장짜리 Job 12개를 먼저, B가 30초 뒤 12개를 냈습니다. B 제출 30초 뒤 A는 40, B는 24였고, 그사이 A의 Job 3개가 선점되었습니다. 8장 × 3 = 24이므로 A는 64장에서 출발했다고 보면 맞습니다(B 제출 직전 snapshot은 없음).

1. **B가 자기 몫 16을 회수**: B는 쿼터 안이므로 share를 비교하지 않고 A에서 2개를 선점합니다(`InCohortReclamation` 2건). A 48(빌림 16, DRS 16/64 × 1000 = 250), B 16(DRS 0).
2. **C의 빈 16장을 나눔**: B가 하나 더 들어가면 B 24(빌림 8, share 125)가 됩니다. A에서 하나를 빼면 A 40(빌림 8, share 125)이 됩니다. `LessThanOrEqualToFinalShare`(125 ≤ 125)를 만족하므로 선점합니다(`InCohortFairSharing` 1건).
3. **멈춤**: B가 또 하나 들어가면 B 32(빌림 16, share 250)가 됩니다. A에서 하나를 더 빼면 A 32(빌림 0, share 0)이 됩니다. 250 ≤ 0이 아니고, `LessThanInitialShare`(250 < 125)도 아니므로 선점하지 않습니다. 결과는 **A 8 / B 8**입니다.
4. A의 Job이 끝난 뒤 B가 48장(빌림 32)을 썼고, 로그의 `weightedShare`는 500이었습니다. 32 / 64 × 1000 ÷ weight 1 = 500으로 계산과 같습니다.

> [!NOTE]
> 이 계산은 위 로그 숫자를 공식 문서와 소스의 공식에 넣어 맞춰 본 것입니다. 사이클마다 Kueue가 실제로 어떤 순서로 후보를 평가했는지는 로그에 남아 있지 않습니다.

## 6. 이 저장소의 설정

Helm values는 [manifests/kueue/values.yaml](../manifests/kueue/values.yaml), 큐는 [manifests/kueue/](../manifests/kueue/)에 있습니다. Kueue Configuration은 `managerConfig.structuredOverrides`로 넣었습니다.

| 설정 | 값 | 이유 |
|---|---|---|
| `controllerManager.nodeSelector` | `role: system` | controller를 GPU 노드가 아닌 시스템 노드에 둠 |
| `waitForPodsReady.timeout` | `2m` | 테스트용으로 짧게 둠([S5c](test-scenarios.md#s5c)에서 2분 뒤 evict 확인). 가짜 GPU 노드라 이미지가 작음. 실제 큰 이미지에는 짧음([9장](#9-운영할-때-주의할-점)) |
| `waitForPodsReady.recoveryTimeout` | `1m` | 실행 중 Pod가 빠지면 1분 안에 정리([S8](test-scenarios.md#s8)) |
| `waitForPodsReady.blockAdmission` | `false` | `true`로 두면 Workload 2,000개 중 600초에 54개만 admit됨([L1](test-scenarios.md#l1)) |
| `requeuingStrategy` | `timestamp: Eviction`, base 30s, max 300s | evict된 Workload를 뒤로 보내고 재시도 간격을 짧게 둠 |
| `fairSharing.preemptionStrategies` | `[LessThanOrEqualToFinalShare, LessThanInitialShare]` | Fair Sharing 켜기([S4](test-scenarios.md#s4)). 공식 문서 예시와 같은 조합 |
| `enablePrometheus` | `false` | metric 수집 안 함 |
| ClusterQueue `queueingStrategy` | `BestEffortFIFO` | 큰 Job이 막혀도 작은 Job이 들어가게 함 |
| ClusterQueue `preemption` | `withinClusterQueue: LowerPriority`, `reclaimWithinCohort: Any`, `borrowWithinCohort: {policy: LowerPriority, maxPriorityThreshold: 500}` | 팀 내 우선순위 선점, 빌려준 GPU 회수 |
| ResourceFlavor `fake-gpu` | `nodeLabels`, `nodeTaints`, `tolerations`, `topologyName: fake-gpu-topology` | GPU 노드로 보내고 TAS를 켬. Topology는 block → rack → hostname |
| alpha(필요할 때만) | `enableAlphaAPIs=true`, feature gate `ConfigurablePreemptions`, `ConfigurablePreemptionLimits` | [S10](test-scenarios.md#s10). [scripts/phase1-kueue.sh](../scripts/phase1-kueue.sh)의 `kueue_gates on`이 켜고 끔 |

> [!WARNING]
> 공식 문서는 `borrowWithinCohort`를 "Classic Preemption에서만 쓰고 Fair Sharing과는 쓰지 않는다"고 적고 있습니다. 이 저장소는 Fair Sharing을 켠 채 이 필드를 두었습니다. ClusterQueue는 문제없이 만들어졌지만, 이 필드가 실제로 적용되는지는 확인하지 않았습니다(확인 못 함).

## 7. 테스트에서 확인한 동작

| 동작 | 결과 | 테스트 |
|---|---|---|
| 팀별 쿼터 | A 32 / B 16 / C 16만 Admitted, 나머지 `WaitingForQuota` | [S1](test-scenarios.md#s1) |
| 같은 ClusterQueue 우선순위 선점 | low 하나 `Preempted: InClusterQueue`, 다른 팀 영향 없음 | [S2](test-scenarios.md#s2) |
| 빌려 쓰기와 회수 | A가 64장 사용 → B 제출 후 A Job 하나 `InCohortReclamation`, 64 → 48 | [S3](test-scenarios.md#s3) |
| Fair Sharing | C의 빈 16장이 A 8 / B 8, `InCohortFairSharing` | [S4](test-scenarios.md#s4) |
| Job 단위 admission | Phase 0의 deadlock 조건에서 하나만 Admitted, GPU를 쥐고 노는 Pod 없음 | [S5a](test-scenarios.md#s5a) |
| TAS가 실제 용량 확인 | 노드 1대 cordon 시 "fit only 7 out of 8 pod(s)"로 admission 거부 | [S5b](test-scenarios.md#s5b) |
| TAS 없는 flavor + waitForPodsReady | Pod 7개 Running → 2분 뒤 `EvictedDueToPodsReadyTimeout` → 재admit. 그동안 GPU 56장이 놂 | [S5c](test-scenarios.md#s5c) |
| TAS required / preferred | rack·block 안에 배치, 안 맞으면 `TopologyPlacementFailed` | [S6](test-scenarios.md#s6), [S6b](test-scenarios.md#s6b) |
| Kueue 밖 GPU Pod와 경합 | 3회 모두 Pod 7개만 Running(gang 깨짐) | [S7](test-scenarios.md#s7) |
| ValidatingAdmissionPolicy로 차단 | 일반 Pod `denied`, Kueue Pod 8개 Running | [S7b](test-scenarios.md#s7b) |
| 노드 장애 | 30초 안에 `NodeFailures`로 Workload 전체 evict, uncordon 후 재실행 | [S8](test-scenarios.md#s8) |
| 우선순위 label 변경 | Pending Job을 high로(500 → 1000) 바꾸자 선점 발생, Admitted Job을 low로 바꾸자 선점당함 | [S9](test-scenarios.md#s9) |
| 최소 실행 시간 보장(alpha) | 120초 넘은 Workload만 선점 | [S10a](test-scenarios.md#s10a) |
| 선점 빈도 제한(alpha) | 300초에 1회만 선점 | [S10b](test-scenarios.md#s10b) |
| 마감 기반 우선순위 controller | 마감이 가까운 Job만 high로 바뀌고 선점 | [S11](test-scenarios.md#s11) |
| GPU fragmentation | TAS flavor는 노드 2대를 비워 8장 Job 2개 실행, TAS 없으면 0개 | [F1](test-scenarios.md#f1) |
| 대규모 처리량 | KWOK(Kubernetes WithOut Kubelet) 192노드에서 Workload 2,000개 중 600초에 1,969개 admit(`blockAdmission: false`) | [L1](test-scenarios.md#l1) |
| 대량 선점 | high 150개 중 30초 안에 137개 admit, low 124개 선점 | [L2](test-scenarios.md#l2) |
| 대규모 TAS | `required: rack` 300개, 60초에 265개 admit | [L4](test-scenarios.md#l4) |
| Volcano가 bind해도 Kueue 기능 유지 | 선점·TAS nodeSelector를 Volcano가 그대로 따름 | [KV3](test-scenarios.md#kv3), [KV4](test-scenarios.md#kv4) |

## 8. 확장 지점

Kueue는 스케줄러 안에 코드를 넣는 plugin이 없습니다. 정렬이나 선점 알고리즘 자체를 바꾸려면 fork해야 합니다. 대신 아래 API 수준 확장 지점이 있습니다(자세한 비교: [preemption-and-extension.md](preemption-and-extension.md), [custom-scheduling.md](custom-scheduling.md)).

| 확장 지점 | 동작 | 이 저장소 |
|---|---|---|
| Job label `kueue.x-k8s.io/priority-class` 변경 | Workload 우선순위가 바뀌고 선점에 반영됨. 공식 label 설명은 "선점에 쓸 수 있도록 항상 변경 가능" | ✅ [S9](test-scenarios.md#s9), [S11](test-scenarios.md#s11), Go 샘플 [operators/deadline-priority/](../operators/deadline-priority/) |
| [AdmissionCheck](https://kueue.sigs.k8s.io/docs/concepts/admission_check/) | 쿼터를 잡은 Workload를 외부 controller가 `status.admissionChecks`에 `Pending`/`Ready`/`Retry`/`Rejected`로 판정. ClusterQueue `admissionChecksStrategy.admissionChecks`로 연결 | 테스트 안 함 |
| PreemptionConfig / PreemptionLimit(alpha) | 선점 후보 규칙(실행 시간, 생성 후 경과 시간, label, 우선순위)과 시간 창당 횟수 제한. alpha에서는 classic·Fair Sharing 후보 **뒤에** 추가됨 | ✅ [S10a](test-scenarios.md#s10a), [S10b](test-scenarios.md#s10b) |
| Workload `spec.active` | `false`로 바꾸면 실행 중이어도 evict하고 다시 넣지 않음 | 테스트 안 함 |
| Workload `spec.maximumExecutionTimeSeconds`(Job label `kueue.x-k8s.io/max-exec-time-seconds`) | admit된 시간 합계가 넘으면 자동 비활성화(공식 문서 기준, 이 저장소에서 미검증) | 테스트 안 함 |
| Job annotation `kueue.x-k8s.io/admission-gated-by` | 외부 gate 이름이 남아 있는 동안 Quota Reservation 단계에 들어가지 않음(`AdmissionGatedBy`, 기본 켜짐. 공식 문서 기준, 이 저장소에서 미검증) | 테스트 안 함 |
| jobframework / `integrations.externalFrameworks` | 사내 CRD를 Kueue가 관리하는 Job으로 연동([Integrate a custom Job](https://kueue.sigs.k8s.io/docs/tasks/dev/integrate_a_custom_job/)) | 테스트 안 함 |

## 9. 운영할 때 주의할 점

- **대규모에서는 `blockAdmission`을 끕니다.** 켜면 사실상 한 번에 하나씩 admit합니다([L1](test-scenarios.md#l1)). 큰 `BestEffortFIFO` 큐에서 뒤쪽 Workload가 오래 기다리면 `inadmissibleWorkloadRequeuer.batchPeriod`를 늘리는 방법이 있습니다(beta, 공식 문서 기준, 이 저장소에서 미검증). 기본 Configuration의 API 클라이언트 값은 `clientConnection.qps: 300`, `burst: 500`입니다.
- **webhook이 죽으면 Job을 만들 수 없습니다.** chart의 `mjob.kb.io`는 `failurePolicy: Fail`이고, 기본 `namespaceSelector`는 `kube-system`과 Kueue namespace만 뺍니다. 그래서 queue-name label이 없는 Job도 이 webhook을 거칩니다. controller-manager가 내려가 있으면 다른 모든 namespace에서 batch/v1 Job 생성이 실패합니다. replica 수, PodDisruptionBudget(chart `controllerManager.podDisruptionBudget`), 노드 배치를 같이 정해야 합니다.
- **Kueue 밖 Pod는 Kueue가 모릅니다.** 쿼터는 Kueue가 admit한 Workload만 셉니다. 같은 GPU 노드에 다른 Pod가 들어오면 gang이 깨집니다([S7](test-scenarios.md#s7)). [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/)로 label `kueue.x-k8s.io/cluster-queue-name`이 없는 GPU Pod를 막습니다([S7b](test-scenarios.md#s7b), [정책](../manifests/kueue/04-deny-gpu-without-queue.yaml)). 이 label은 사용자가 직접 붙일 수도 있으므로 엄격하게 하려면 추가 조건이 필요합니다.
- **GPU flavor에는 TAS를 켭니다.** TAS가 없으면 쿼터와 실제 노드가 어긋날 때 timeout까지 GPU가 놉니다([S5c](test-scenarios.md#s5c)). TAS가 있으면 admission 단계에서 막습니다([S5b](test-scenarios.md#s5b)).
- **`waitForPodsReady.timeout`은 이미지 pull 시간보다 길어야 합니다.** timeout은 admission 시점부터 재고, 그 안에 이미지 pull도 들어갑니다. 10.2GB 이미지를 새 노드에서 받으면 첫 Pod 생성부터 마지막 컨테이너 시작까지(gang 시작) private ECR(Amazon Elastic Container Registry) + VPC(Virtual Private Cloud) endpoint에서 노드 8~128대 모두 277~282초였습니다. public ECR + NAT(Network Address Translation) gateway에서는 128대일 때 789초였습니다([I1b](test-scenarios.md#i1b), [I1b-vpce](test-scenarios.md#i1b-vpce)). 이 저장소의 `2m`이라면 이런 Job은 매번 evict됩니다. 큰 이미지를 쓰면 gang 시작 시간보다 넉넉하게 두거나, 노드에 이미지를 미리 받아 둡니다([I1c](test-scenarios.md#i1c) 1초 이내, [image-pull.md](image-pull.md)). 스케줄링 실패만 빨리 끊으려면 alpha `unscheduledTimeout`이 있습니다(공식 문서 기준, 이 저장소에서 미검증).
- **선점은 Job `suspend`입니다.** Pod가 지워지므로 학습 코드가 SIGTERM에 checkpoint를 저장해야 합니다. 저장 시간은 Pod `terminationGracePeriodSeconds`로만 줄 수 있습니다([policy-support.md](policy-support.md)).
- **metric**(공식 [metrics reference](https://kueue.sigs.k8s.io/docs/reference/metrics/) 기준, 이 저장소는 수집 안 함): 대기열 `kueue_pending_workloads`(status `active`/`inadmissible`), 대기 시간 `kueue_admission_wait_time_seconds`, admission 후 Ready까지 `kueue_admitted_until_ready_wait_time_seconds`, 스케줄링 사이클 `kueue_admission_attempt_duration_seconds`, 선점 `kueue_preempted_workloads_total`(reason별), evict `kueue_evicted_workloads_total`(`PodsReadyTimeout` 등), 사용량 `kueue_cluster_queue_resource_usage`, 공정 분배 `kueue_cluster_queue_weighted_share`.
- **alpha API는 바뀝니다.** PreemptionConfig는 beta에서 ClusterQueue annotation 대신 spec 필드로 바뀔 예정입니다([preemption-and-extension.md](preemption-and-extension.md)).

## 참고자료

- Kueue 문서: [Overview](https://kueue.sigs.k8s.io/docs/overview/) · [Concepts](https://kueue.sigs.k8s.io/docs/concepts/) · [Admission](https://kueue.sigs.k8s.io/docs/concepts/admission/)
- 객체: [ClusterQueue](https://kueue.sigs.k8s.io/docs/concepts/cluster_queue/) · [LocalQueue](https://kueue.sigs.k8s.io/docs/concepts/local_queue/) · [Cohort](https://kueue.sigs.k8s.io/docs/concepts/cohort/) · [ResourceFlavor](https://kueue.sigs.k8s.io/docs/concepts/resource_flavor/) · [Workload](https://kueue.sigs.k8s.io/docs/concepts/workload/) · [WorkloadPriorityClass](https://kueue.sigs.k8s.io/docs/concepts/workload_priority_class/) · [AdmissionCheck](https://kueue.sigs.k8s.io/docs/concepts/admission_check/) · [Topology](https://kueue.sigs.k8s.io/docs/concepts/topology/)
- 동작: [Preemption](https://kueue.sigs.k8s.io/docs/concepts/preemption/) · [Configurable Preemption](https://kueue.sigs.k8s.io/docs/concepts/preemption/configurable_preemption/) · [Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/fair_sharing/) · [Topology Aware Scheduling](https://kueue.sigs.k8s.io/docs/concepts/topology_aware_scheduling/) · [All-or-nothing with ready Pods](https://kueue.sigs.k8s.io/docs/tasks/manage/setup_wait_for_pods_ready/) · [Optimize Scheduler Parameters](https://kueue.sigs.k8s.io/docs/tasks/manage/optimize_scheduler_parameters/)
- Reference: [v1beta2 API](https://kueue.sigs.k8s.io/docs/reference/kueue.v1beta2/) · [v1alpha1 API](https://kueue.sigs.k8s.io/docs/reference/kueue.v1alpha1/) · [Configuration v1beta2](https://kueue.sigs.k8s.io/docs/reference/kueue-config.v1beta2/) · [Labels and Annotations](https://kueue.sigs.k8s.io/docs/reference/labels-and-annotations/) · [Metrics](https://kueue.sigs.k8s.io/docs/reference/metrics/)
- 소스(v0.21.2): [kubernetes-sigs/kueue](https://github.com/kubernetes-sigs/kueue/tree/v0.21.2) · [scheduler.go](https://github.com/kubernetes-sigs/kueue/blob/v0.21.2/pkg/scheduler/scheduler.go) · [fair_sharing.go](https://github.com/kubernetes-sigs/kueue/blob/v0.21.2/pkg/cache/scheduler/fair_sharing.go) · [Helm chart values](https://github.com/kubernetes-sigs/kueue/blob/v0.21.2/charts/kueue/values.yaml) · [KEP-1714 Fair Sharing](https://github.com/kubernetes-sigs/kueue/tree/main/keps/1714-fair-sharing)
- 이 저장소: [architecture.md](architecture.md) · [concepts.md](concepts.md) · [policy-support.md](policy-support.md) · [test-results.md](test-results.md)
