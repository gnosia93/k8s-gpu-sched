# 테스트 환경과 결과

[← README](../README.md) · 원본 로그: [results/](../results/)

## 4. 테스트 환경

- Amazon EKS(Amazon Elastic Kubernetes Service) 1.35, ap-northeast-2. 클러스터 정의: [infra/cluster.yaml](../infra/cluster.yaml)
- 가짜 GPU(Graphics Processing Unit) 노드(m5.xlarge에 `nvidia.com/gpu` extended resource를 patch), 실제 GPU 노드(g6.xlarge L4, p4d.24xlarge A100), [KWOK(Kubernetes WithOut Kubelet)](https://kwok.sigs.k8s.io/) 가짜 노드(대규모 테스트)
- 자세한 내용: [docs/test-plan.md](test-plan.md)
- 테스트마다 만든 오브젝트(종류, 개수, Pod 수, GPU), 절차, 측정과 판정 기준: [docs/test-scenarios.md](test-scenarios.md)

## 5. 테스트 결과

> [!NOTE]
> 판정 기호: ✅ 기대대로 동작 / ⚠️ 동작하지만 주의할 점 있음 / ❌ 기대와 다름. 테스트 환경은 [4. 테스트 환경](test-results.md#4-테스트-환경)과 같고, 가짜 GPU 노드 8대 × 8 = GPU 64장입니다.

### Phase 0. 기준선: 기본 kube-scheduler만 사용

분산 학습처럼 **모든 Pod가 모여야(rendezvous) 시작하는** Job 2개를 동시에 제출했습니다. 두 Job을 합친 요청(80장)이 클러스터(64장)보다 큽니다.

| 조건 | 시행 | deadlock | partial | clean | 결과 |
|---|---|---|---|---|---|
| Job당 Pod 5개 × GPU 8 | 5회 | 0 | 5 | 0 | ⚠️ 매번 한 Job은 실행되지만, 다른 Job이 Pod 3개로 **GPU 24장(37.5%)을 붙잡고 놂** |
| Job당 Pod 10개 × GPU 4 | 5회 | **2** | 3 | 0 | ❌ 5번 중 2번은 **GPU 64장을 모두 붙잡고 두 Job 모두 시작하지 못함**(Pod 9개/7개) |

> [!NOTE]
> **deadlock**: 두 Job 모두 Pod를 일부만 받아서 서로 상대가 GPU를 놓기를 기다리는 상태입니다. **partial**: 한 Job은 실행되지만 다른 Job이 GPU를 일부 붙잡고 기다리는 상태입니다. **clean**: 낭비 없이 한 Job만 실행되는 상태입니다.

Pod 수가 많을수록 Job controller가 Pod를 묶음 단위로 만들면서 두 Job의 Pod가 섞이고, 그래서 deadlock이 잘 생깁니다. 기본 kube-scheduler만으로는 분산 학습 Job의 GPU 낭비와 deadlock을 막을 수 없습니다. 근거: [results/phase0/](../results/phase0/)

### Phase 1. Kueue v0.21.2

큐 구성: [ClusterQueue](https://kueue.sigs.k8s.io/docs/concepts/cluster_queue/) 3개(team-a 32, team-b 16, team-c 16)를 [cohort](https://kueue.sigs.k8s.io/docs/concepts/cohort/) `gpu-pool`로 묶음. 선점 정책은 `withinClusterQueue: LowerPriority`, `reclaimWithinCohort: Any`. 매니페스트: [manifests/kueue/](../manifests/kueue/)

| ID | 시나리오 | 기대 결과 | 실제 결과 | 판정 |
|---|---|---|---|---|
| [S1](test-scenarios.md#s1) | 세 팀이 동시에 쿼터의 2배를 제출 | 팀별로 쿼터만큼만 실행 | A 32 / B 16 / C 16만 Admitted, 나머지는 `WaitingForQuota` | ✅ [로그](../results/phase1/s1-quota.md) |
| [S2](test-scenarios.md#s2) | 같은 큐에서 low로 쿼터를 채운 뒤 high 제출 | low 하나가 선점되고 high 실행 | `job-a-low-1`이 `Preempted: InClusterQueue`, high Admitted. 다른 팀은 영향 없음 | ✅ [로그](../results/phase1/s2-priority-preemption.md) |
| [S3](test-scenarios.md#s3) | A가 B, C의 빈 쿼터를 빌려 64장 사용 → B가 제출 | B 몫을 A에게서 회수 | A가 GPU 32장을 빌려 씀 → B 제출 후 A의 Job 하나가 `Preempted: InCohortReclamation`, B Admitted | ✅ [로그](../results/phase1/s3-borrow-reclaim.md) |
| [S4](test-scenarios.md#s4) | C가 비운 16장을 A, B가 경쟁. A가 30초 먼저 대량 제출 | 먼저 온 A가 독차지하지 않고 공정하게 나눔 | 빌린 16장이 **A 8 / B 8**로 나뉨. 그 과정에서 A의 Job 하나가 `Preempted: InCohortFairSharing`. A가 끝난 뒤에는 B가 남는 GPU를 모두 사용(48장) | ✅ [로그](../results/phase1/s4-fair-sharing.md) |
| [S5a](test-scenarios.md#s5a) | Phase 0과 같은 Job 2개(Pod 5 × GPU 8)를 [Kueue](https://kueue.sigs.k8s.io/docs/overview/)로 제출 | deadlock 없이 하나씩 실행 | 하나는 Admitted(Pod 5개 모두 Running), 하나는 Pending. **GPU를 붙잡고 노는 Pod 없음** | ✅ [로그](../results/phase1/s5-gang.md) |
| [S5b](test-scenarios.md#s5b) | 노드 1대 cordon(실제 GPU 56, 쿼터 64) 후 64장 Job 제출. [TAS(Topology-Aware Scheduling)](https://kueue.sigs.k8s.io/docs/concepts/topology_aware_scheduling/) flavor | waitForPodsReady로 evict 후 재대기 | **TAS가 실제 노드 용량을 보고 admission 자체를 거부**("fit only 7 out of 8 pod(s)"). Pod를 만들지 않아 GPU 낭비 없음 | ✅ (기대보다 좋음) [로그](../results/phase1/s5-gang.md) |
| [S5c](test-scenarios.md#s5c) | [S5b](test-scenarios.md#s5b)와 같은 상황, TAS 없는 flavor | waitForPodsReady로 evict 후 재대기 | Admitted → Pod 7개 Running, 1개 Pending → 2분 뒤 `EvictedDueToPodsReadyTimeout` → Pod 삭제 후 다시 admit(requeue count=1) | ⚠️ 동작하지만 timeout까지 **GPU 56장이 놀고**, 노드가 복구되지 않으면 계속 반복 [로그](../results/phase1/s5c-wait-for-pods-ready.md) |
| [S6](test-scenarios.md#s6) | TAS required=rack / block | 같은 rack / block에만 배치, 안 들어가면 Pending | Pod 2개 → 같은 rack. Pod 4개 → 같은 block. rack에 안 들어가는 Pod 3개 → `TopologyPlacementFailed`로 Pending | ✅ [로그](../results/phase1/s6-tas.md) |
| [S6b](test-scenarios.md#s6b) | TAS preferred=rack, rack 하나를 넘는 Job | 가까운 곳에 최소한으로 나눠 배치 | Pod 3개 → block-0 안 rack 2개. Pod 5개 → block-1 전체 + 1개 | ✅ [로그](../results/phase1/s6b-tas-preferred.md) |
| [S7](test-scenarios.md#s7) | GPU 64장이 빈 상태에서 Kueue Job(Pod 8 × GPU 8)을 제출하고 바로 Kueue 밖 일반 Pod(GPU 8) 생성. TAS flavor | Kueue Job이 깨지지 않음 | 3회 모두 **일반 Pod가 노드 하나를 차지해 Kueue Job은 Pod 7개 Running, 1개 Pending**. TAS는 admission 시점의 노드 상태만 봄 | ❌ [로그](../results/phase1/s7-race-non-kueue-pod.md) |
| [S7b](test-scenarios.md#s7b) | [S7](test-scenarios.md#s7) + [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/) (`kueue.x-k8s.io/cluster-queue-name` label이 없는 GPU Pod 거부) | 일반 Pod 거부, Kueue Pod는 정상 | 일반 Pod는 `denied request`로 생성 실패. Kueue Job Pod 8개 모두 Running(label `cq-team-a`) | ✅ [로그](../results/phase1/s7b-deny-non-kueue-gpu-pod.md) [정책](../manifests/kueue/04-deny-gpu-without-queue.yaml) |
| [S8](test-scenarios.md#s8) | Pod 8 × GPU 8 Job 실행 중 노드 1대 drain(대체 자리 없음) → 90초 뒤 uncordon | Workload 전체 evict 후 노드 복구 시 재실행 | drain 30초 안에 `Evicted: NodeFailures`로 **Workload 전체 evict**(남은 Pod 7개도 정리). 노드가 모자란 동안 `TopologyPlacementFailed`로 재admission 보류. uncordon 후 다시 Admitted, 64장 사용 | ✅ [로그](../results/phase1/s8-node-failure.md) |
| [S9](test-scenarios.md#s9) | 팀 A 쿼터가 찬 상태에서 Pending Job의 `kueue.x-k8s.io/priority-class` label을 high로 변경 → 이후 Admitted Job을 low로 변경 | Workload 우선순위가 바뀌고 선점에 반영 | high로 바꾸자 priority 500→1000, a-2가 `Preempted: InClusterQueue`. low로 바꾸자 1000→100, normal Job에 선점됨. 외부 controller가 label만 바꿔 동적 우선순위를 만들 수 있음 | ✅ [로그](../results/phase1/s9-priority-label-change.md) |
| [S10a](test-scenarios.md#s10a) | alpha [PreemptionConfig](https://github.com/kubernetes-sigs/kueue/tree/main/keps/13396-configurable-preemptions)(`timeConstraints.execution.minSeconds: 120`) 연결, 팀 내 classical 선점은 Never. a-old(165초 실행), a-new(15초 실행)가 쿼터를 채운 상태에서 high 2개 제출 | 120초 넘은 Workload만 선점 | 첫 high → **a-old 선점**(`ConfigurablePreemption`), a-new는 보호. 두 번째 high는 Pending → a-new가 120초를 넘기자 선점되어 Admitted. 이벤트: `because of preemption config min-exec-120s rule ...` | ✅ [로그](../results/phase1/s10a-min-exec-time.md) [설정](../manifests/kueue-alpha/preemption-config.yaml) |
| [S10b](test-scenarios.md#s10b) | [S10a](test-scenarios.md#s10a) + alpha [PreemptionLimit(Global, 300초에 1회)](https://github.com/kubernetes-sigs/kueue/tree/main/keps/16925-preemption-limits). low 2개(둘 다 120초 이상)가 쿼터를 채운 상태에서 high 2개 동시 제출 | 첫 300초 동안 선점 1회만 | 60초 후 선점 1회(status `Global: 1`), 두 번째 high는 Pending. 330초 후 두 번째 선점, high 2개 모두 Admitted | ✅ [로그](../results/phase1/s10b-preemption-limit.md) [설정](../manifests/kueue-alpha/preemption-limit.yaml) |
| [S11](test-scenarios.md#s11) | 마감 시각 기반 우선순위 controller([scripts/deadline-priority-controller.sh](../scripts/deadline-priority-controller.sh)). 팀 A 쿼터가 찬 상태에서 a-urgent(마감 5분 후), a-later(마감 5일 후) 제출 | 마감이 가까운 Job만 우선순위가 올라가고 선점 | controller가 a-urgent만 normal → high로 변경. 60초 안에 a-2가 `Preempted: InClusterQueue`, a-urgent Admitted. a-later는 normal로 Pending | ✅ [로그](../results/phase1/s11-deadline-controller.md) |

**Phase 1 정리**
- Kueue는 쿼터, 우선순위 선점, cohort 빌려 쓰기와 회수, [Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/fair_sharing/)을 **설정만으로** 기대대로 처리했습니다.
- **deadlock을 막는 방식은 "Job 단위 admission"입니다.** Job 전체 쿼터가 확보될 때만 Pod를 만들기 때문에 Phase 0의 deadlock과 partial이 생기지 않았습니다.
- **Kueue를 거치지 않는 GPU Pod는 gang을 깹니다([S7](test-scenarios.md#s7)).** Kueue가 admission한 뒤 kube-scheduler가 bind하기 전에 다른 Pod가 자리를 가져갈 수 있습니다. GPU 노드를 Kueue 전용으로 쓰려면 **ValidatingAdmissionPolicy로 Kueue 밖 GPU Pod를 막는 것**이 필요합니다([S7b](test-scenarios.md#s7b)). 정책은 Kueue가 admission 때 Pod에 붙이는 `kueue.x-k8s.io/cluster-queue-name` label을 확인합니다. `queue-name` label은 Pod에 복사되지 않으므로 이 label로 검사하면 Kueue Pod까지 막힙니다(첫 실행에서 실제로 발생). 다만 사용자가 일반 Pod에 이 label을 직접 붙이면 통과하므로, 엄격하게 하려면 Kueue가 관리하는 Pod인지(ownerReference가 Kueue 연동 Job인지, scheduling gate 등)를 추가로 확인해야 합니다.
- 쿼터는 숫자일 뿐이라 **실제 노드 상태**(cordon, 장애)와 어긋날 수 있습니다. 이때 TAS를 켠 flavor는 admission 단계에서 막아 주고, TAS가 없으면 [`waitForPodsReady`](https://kueue.sigs.k8s.io/docs/tasks/manage/setup_wait_for_pods_ready/) timeout 동안 GPU가 놉니다. **GPU flavor에는 TAS를 켜 두는 것을 권장합니다.**

### Phase 2-1. Volcano v1.16.1

Queue 구성: team-a `deserved` 32 / team-b 16 / team-c 16, `capability` 64, `reclaimable: true`. 스케줄러 설정은 `enqueue, allocate, preempt, reclaim, backfill` action과 `priority, gang, drf, predicates, capacity, nodeorder, binpack` 플러그인입니다. Job은 Kueue 테스트와 같은 batch/v1 Job에 [PodGroup](https://volcano.sh/en/docs/podgroup/)(`minMember` = Pod 수)을 연결했습니다. 매니페스트: [manifests/volcano/](../manifests/volcano/)

| ID | 시나리오 (Kueue 대응) | 실제 결과 | 판정 |
|---|---|---|---|
| [V0](test-scenarios.md#v0) | Phase 0 deadlock 조건 ([S5a](test-scenarios.md#s5a)) | 3번 모두 한 Job은 Pod 10개 전부 Running, 다른 Job은 0개(`NotEnoughResources`). **GPU를 붙잡고 노는 Pod 없음** | ✅ [로그](../results/phase2-volcano/v0-gang-deadlock.md) |
| [V2](test-scenarios.md#v2) | 같은 큐 우선순위 선점 ([S2](test-scenarios.md#s2)) | `backoffLimit: 0`: low Job 2개(32장)가 깨지고 둘 다 Failed, 16장이 놂. **`backoffLimit: 6`: low 1개(16장)만 선점되고 Pod가 다시 만들어져 대기, team-a 32/32 사용** | ⚠️ [1차](../results/phase2-volcano/v2-priority-preemption.md) / ✅ [재실행](../results/phase2-volcano-backoff6/v2-priority-preemption.md) |
| [V3](test-scenarios.md#v3) | 빌려 쓰기와 회수 ([S3](test-scenarios.md#s3)) | `backoffLimit: 6`: B 제출 후 A가 64 → 48로 **필요한 16장만** 회수. evict를 Pod 단위로 해서 A의 Job 2개(a-3, a-4)에서 Pod 1개씩 빠졌고, 180초 뒤에도 두 Job 모두 Pod 1개 Running + 1개 Pending(PodGroup `Unknown`)으로 **gang이 반쯤 남은 채** GPU 16장을 쥐고 있었음 | ✅ [로그](../results/phase2-volcano-backoff6/v3-borrow-reclaim.md) |
| [V4](test-scenarios.md#v4) | 공정 분배 ([S4](test-scenarios.md#s4)) | 최종 A 32 / B 32. C의 빈 16장이 **전부 나중에 온 B로** 감(Kueue는 8/8). 전환 중에 GPU가 놂(30초 후 24장, 120초 후 16장) | ⚠️ [로그](../results/phase2-volcano-backoff6/v4-fair-sharing.md) |
| [V5](test-scenarios.md#v5) | 노드 부족: cordon 후 64장 Job ([S5b](test-scenarios.md#s5b)/S5c) | 8개를 다 놓을 수 없으니 **하나도 bind하지 않음**(Pending 8). uncordon 30초 후 8개 한꺼번에 Running | ✅ [로그](../results/phase2-volcano/v5-gang-node-shortage.md) |

**[Volcano](https://volcano.sh/en/docs/) 정리**
- **Pod 단위 gang**이라 실제 노드 상태를 보고 배치합니다. 노드가 부족해도 일부만 뜨는 일이 없습니다([V5](test-scenarios.md#v5)). Kueue는 TAS를 켜야 같은 효과가 납니다.
- 선점과 회수는 **Pod를 evict**하는 방식입니다. batch/v1 Job을 `backoffLimit: 0`으로 쓰면 선점된 Job이 바로 **Failed**가 되고, 상태가 꼬여 과잉 선점까지 일어났습니다.

> [!WARNING]
> Volcano에서 batch/v1 Job을 쓸 때는 `backoffLimit`을 넉넉히 두거나, `policies: [{event: PodEvicted, action: RestartJob}]`이 있는 **Volcano Job(vcjob)** 을 써야 선점된 작업이 다시 실행됩니다. Kueue는 선점할 때 Job을 **suspend**하고 큐로 돌려보내므로 이 문제가 없습니다.

### Phase 2-2. KAI Scheduler v0.22.0

Queue 구성: 부모 `gpu-pool` 아래 team-a `quota` 32 / team-b 16 / team-c 16, `limit` 64, `overQuotaWeight` 1. Job은 같은 batch/v1 Job에 `kai.scheduler/batch-min-member` annotation(= Pod 수)을 붙여 gang을 걸었습니다. PriorityClass는 KAI 기본값인 `train`(50)을 low/normal로, `build-preemptible`(75)을 high로 썼습니다. [K0](test-scenarios.md#k0)~[K5](test-scenarios.md#k5)는 `backoffLimit: 6`, [K9](test-scenarios.md#k9)·[K11](test-scenarios.md#k11)은 스크립트 기본값 `backoffLimit: 0`입니다. 매니페스트: [manifests/kai/](../manifests/kai/)

> [!NOTE]
> **KAI의 preemptible 구분**: PriorityClass 값이 **100 이상이면 non-preemptible**이 됩니다. non-preemptible 작업은 선점당하지 않는 대신 자기 큐의 `quota` 안에서만 실행되고 빌려 쓰기(over-quota)를 할 수 없습니다. 기본 제공 PriorityClass는 `train`(50), `build-preemptible`(75), `build`(100), `inference`(125)입니다.

| ID | 시나리오 (Kueue 대응) | 실제 결과 | 판정 |
|---|---|---|---|
| [K0](test-scenarios.md#k0) | Phase 0 deadlock 조건 ([S5a](test-scenarios.md#s5a)) | 3번 모두 한 Job은 Pod 10개 전부 Running, 다른 Job은 0개(`OverLimit`). 낭비 없음 | ✅ [로그](../results/phase2-kai/k0-gang-deadlock.md) |
| [K2](test-scenarios.md#k2) | 같은 큐 우선순위 선점 ([S2](test-scenarios.md#s2)) | low Job **하나의 Pod 2개를 함께** evict(필요한 16장만), team-a 32/32 유지 | ✅ [로그](../results/phase2-kai/k2-priority-preemption.md) |
| [K3](test-scenarios.md#k3) | 빌려 쓰기와 회수 ([S3](test-scenarios.md#s3)) | A의 가장 최근 Job **하나를 통째로** 회수, 64 → 48 | ✅ [로그](../results/phase2-kai/k3-borrow-reclaim.md) |
| [K4](test-scenarios.md#k4) | 공정 분배 ([S4](test-scenarios.md#s4)) | C의 빈 16장을 **A 8 / B 8**로 나눔(A 40, B 24). 전환 중에도 64장 모두 사용. A가 끝난 뒤 B가 48장 사용 | ✅ [로그](../results/phase2-kai/k4-fair-sharing.md) |
| [K5](test-scenarios.md#k5) | 노드 부족: cordon 후 64장 Job ([S5b](test-scenarios.md#s5b)/S5c) | "Resources were found for 7 pods while 8 are required"로 하나도 bind하지 않음. uncordon 30초 후 8개 Running | ✅ [로그](../results/phase2-kai/k5-gang-node-shortage.md) |

**KAI 정리**
- 시나리오 5개가 모두 기대대로 동작했고, **선점과 회수를 gang(Job) 단위로** 해서 가장 깔끔했습니다.
- Queue에 [`preemptMinRuntime`](https://github.com/kai-scheduler/KAI-Scheduler/tree/main/docs/queues), `reclaimMinRuntime`(최소 실행 시간을 보장한 뒤에만 선점이나 회수 허용)이 있습니다. Kueue와 Volcano에는 없는 운영 정책입니다.
- PriorityClass 100이 preemptible 여부를 가르는 기준이라, **기존 PriorityClass 체계를 그대로 가져오면** 의도치 않게 빌려 쓰기가 막힐 수 있습니다.

### 실행 중 우선순위 올리기 (K9, V9, K11, V11)

| ID | 시나리오 | 결과 | 판정 |
|---|---|---|---|
| [K9](test-scenarios.md#k9) | KAI. 팀 A가 train(50) 2개로 쿼터를 채운 상태에서 Pending인 a-3의 PodGroup `spec.priorityClassName`을 build-preemptible(75)로 변경. 이어서 Job에 `priorityClassName` label 추가 | PodGroup 값은 **15초 안에 pod-grouper가 `train`으로 되돌림**. 되돌리기 전 잠깐 사이에 스케줄러가 a-2를 선점함("preempted by higher priority workload"). Job label은 PodGroup에 반영되지 않음 | ⚠️ 공식 방법 없음, 반영 여부가 타이밍에 달림 [로그](../results/phase2-kai/k9-priority-raise.md) |
| [V9](test-scenarios.md#v9) | Volcano. 같은 조건(team-a가 vc-low 2개로 deserved 32를 채움)에서 Pending인 a-3의 PodGroup `spec.priorityClassName`을 vc-high로 변경 | 변경이 **유지됨**(15초 뒤에도 vc-high). 75초 안에 a-3이 선점해서 Running. 그런데 Volcano가 **a-1과 a-2에서 Pod를 하나씩만** evict함. a-1, a-2는 각각 Pod 1개 Running + 1개 Pending으로 남아 GPU 16장을 쥐고 계속 기다림(135초 뒤에도 같음) | ⚠️ 우선순위 올리기는 됨. 선점이 Pod 단위라 gang 2개가 반쯤 남음 [로그](../results/phase2-volcano/v9-priority-raise.md) |
| [K11](test-scenarios.md#k11) | KAI. 마감 기반 controller(`BACKEND=kai`): Pending Job만 높은 PriorityClass로 다시 만들기. a-urgent(마감 5분), a-later(5일), 실행 중인 a-1(마감 5분) | a-urgent만 train → build로 재생성, a-2를 gang 단위로 선점하고 Running. a-later는 Pending 유지, a-1은 실행 중이라 건너뜀. 선점된 a-2는 Job Failed(`backoffLimit: 0`) | ✅ Pending Job 한정 [로그](../results/phase2-kai/k11-deadline-controller.md) |
| [V11](test-scenarios.md#v11) | Volcano. 마감 기반 controller(`BACKEND=volcano`): PodGroup `priorityClassName` 변경. a-urgent(마감 5분), a-later(5일) | a-urgent만 vc-low → vc-high, 75초 안에 Running. a-1, a-2에서 Pod가 하나씩만 evict되어 두 gang이 반쯤 남음 | ⚠️ 올리기는 됨, 선점이 Pod 단위 [로그](../results/phase2-volcano/v11-deadline-controller.md) |

### Phase 2 비교: 같은 시나리오, 스케줄러별 결과

| 시나리오 | 기본 kube-scheduler | Kueue | Volcano | [KAI Scheduler](https://github.com/kai-scheduler/KAI-Scheduler) |
|---|---|---|---|---|
| deadlock 조건 (Pod 10 × GPU 4 Job 2개) | ❌ deadlock 2/5, partial 3/5 | ✅ Job 단위 admission | ✅ Pod 단위 gang | ✅ Pod 단위 gang |
| 같은 큐 우선순위 선점 | - | ✅ Job 1개 suspend | ✅ 필요한 만큼(`backoffLimit` > 0 필요) | ✅ Job 1개 통째로 |
| 빌려 쓰기와 회수 | - | ✅ Job 1개 suspend | ✅ 필요한 만큼, Pod 단위 evict | ✅ Job 1개 통째로 |
| 공정 분배 (빈 16장) | - | ✅ 8 / 8 | ⚠️ 0 / 16, 전환 중 GPU 놂 | ✅ 8 / 8 |
| 노드 부족 (쿼터 ≥ 실제 GPU) | - | ✅ TAS flavor는 admission 거부 / ⚠️ TAS 없으면 timeout까지 GPU 놂 | ✅ bind하지 않음 | ✅ bind하지 않음 |
| 선점된 Job 처리 | - | **suspend 후 재대기**(Job 실패 없음) | Pod evict(`backoffLimit: 0`이면 Job Failed) | Pod evict(`backoffLimit: 0`이면 Job Failed) |
| 스케줄러 형태 | - | kube-scheduler 그대로 + admission | kube-scheduler 대체 | kube-scheduler 대체 |

### Phase 2-3. Kueue + Volcano 조합

구성: Kueue는 Phase 1과 같은 ClusterQueue(쿼터, 우선순위, 선점, TAS). Pod는 `schedulerName: volcano`와 PodGroup(minMember = Pod 수)으로 Volcano가 bind합니다. Volcano는 `enqueue, allocate, backfill` action만 켜고 제한 없는 Queue 하나(`kueue-admitted`)를 씁니다. 그래서 선점과 회수는 Kueue만 합니다. 매니페스트: [manifests/kueue-volcano/](../manifests/kueue-volcano/), 스크립트: [scripts/phase2-kueue-volcano.sh](../scripts/phase2-kueue-volcano.sh)

| ID | 시나리오 | Kueue 단독 결과 | Kueue + Volcano 결과 | 판정 |
|---|---|---|---|---|
| [KV1](test-scenarios.md#kv1) | 노드 1대 cordon(실제 GPU 56, 쿼터 64), TAS 없는 flavor ([S5c](test-scenarios.md#s5c)와 같은 조건) | Pod 7개 Running, **GPU 56장을 쥐고** 2분 동안 놂([S5c](test-scenarios.md#s5c)) | Kueue는 Admitted지만 **Volcano가 Pod를 하나도 bind하지 않음**(`Pending=8`, `NotEnoughResources`). 노는 GPU는 없음. 다만 Kueue 쿼터 64는 `waitForPodsReady` timeout까지 예약된 채로 남고, 이후 evict와 재admission을 반복 | ✅ GPU 낭비 없음 / ⚠️ 쿼터는 묶임 [로그](../results/phase2-kueue-volcano/kv1-node-shortage-no-tas.md) |
| [KV2](test-scenarios.md#kv2) | GPU 64장이 빈 상태에서 Kueue Job(Pod 8 × GPU 8) 제출 직후 Kueue 밖 일반 Pod(GPU 8) 생성. TAS flavor ([S7](test-scenarios.md#s7)과 같은 조건) | 3회 모두 Pod 7개만 Running, gang 깨짐([S7](test-scenarios.md#s7) ❌) | 3회 모두 **Pod 0개 bind, 8개 Pending**. gang은 깨지지 않았고 나머지 노드 7대는 비어 있음. 단, Job은 일반 Pod가 끝날 때까지 실행되지 않음 | ✅ gang 유지 [로그](../results/phase2-kueue-volcano/kv2-race-non-kueue-pod.md) |
| [KV3](test-scenarios.md#kv3) | 팀 A 쿼터를 low 2개로 채운 뒤 high 제출 ([S2](test-scenarios.md#s2)와 같은 조건) | low 1개 `Preempted: InClusterQueue`([S2](test-scenarios.md#s2)) | 같음. Kueue가 low 1개를 suspend하자 Volcano PodGroup이 `Inqueue`(0/2)로 돌아가고, high PodGroup 2/2 Running. Volcano는 선점하지 않음 | ✅ [로그](../results/phase2-kueue-volcano/kv3-kueue-preemption.md) |
| [KV4](test-scenarios.md#kv4) | Kueue TAS required=rack(Pod 2개), required=block(Pod 4개) | 같은 rack / block에 배치([S6](test-scenarios.md#s6)) | Kueue가 넣은 `kubernetes.io/hostname` nodeSelector를 Volcano가 그대로 지킴. rack 하나(rack-0), block 하나(block-1)에 배치 | ✅ [로그](../results/phase2-kueue-volcano/kv4-tas-with-volcano.md) |

**Kueue + Volcano 정리**
- Kueue의 쿼터, 우선순위, 선점, TAS는 Volcano가 bind해도 그대로 동작했습니다([KV3](test-scenarios.md#kv3), [KV4](test-scenarios.md#kv4)).
- 조합이 Kueue 단독보다 나은 곳은 **"쿼터와 실제 노드가 어긋날 때"**입니다. TAS 없는 flavor에서 노드가 모자라거나([KV1](test-scenarios.md#kv1)), Kueue 밖 Pod가 자리를 가져가는 경우([KV2](test-scenarios.md#kv2))입니다. 이때 Volcano는 Pod를 일부만 bind하지 않습니다. 그래서 GPU를 쥔 채 노는 Pod가 생기지 않습니다.
- 그러나 두 경우 모두 **Job이 실행되지 않는 것은 같습니다.** 그리고 Kueue 쿼터는 timeout까지 묶입니다. Kueue 단독에서도 TAS flavor([S5b](test-scenarios.md#s5b))와 ValidatingAdmissionPolicy([S7b](test-scenarios.md#s7b))를 쓰면 같은 문제를 admission 단계에서 막을 수 있습니다.
- 정리하면, **TAS와 ValidatingAdmissionPolicy를 쓸 수 있으면 Kueue 단독으로 충분합니다.** 조합이 필요한 경우는 두 가지입니다. TAS를 쓸 수 없는 환경(노드 토폴로지 label이 없음 등)이거나, 같은 노드를 Kueue 밖 작업과 꼭 나눠 써야 하는 경우입니다.

### 노드 장애 (N1): 스케줄러별 비교

[S8](test-scenarios.md#s8)과 같은 절차입니다. Pod 8 × GPU 8 Job(`backoffLimit: 6`)이 Running일 때 노드 1대를 drain하고, 90초 뒤 uncordon합니다. 대체 Pod를 놓을 자리는 없습니다.

| 스케줄러 | 노드가 빠진 직후 | 남은 Pod 7개 | 노드 복구 후 | 판정 |
|---|---|---|---|---|
| Kueue + TAS ([S8](test-scenarios.md#s8)) | 30초 안에 `Evicted: NodeFailures`로 Workload 전체 evict(Job suspend) | 모두 정리됨. GPU 반환 | 다시 admit되어 8개 Running | ✅ [로그](../results/phase1/s8-node-failure.md) |
| Volcano | PodGroup `Unknown`(7/8), 대체 Pod 1개 Pending | **계속 Running, GPU 56장을 쥐고 있음**. 실제 분산 학습이라면 통신이 멈춘 채 대기 | 대체 Pod가 bind되어 8개 Running. 하지만 남은 7개는 재시작되지 않음(실제 학습은 대개 다시 시작해야 함) | ⚠️ 장애를 gang 단위로 처리하지 않음 [로그](../results/phase2-volcano/n1-node-failure.md) |
| KAI Scheduler | "Workload doesn't meet the minimum required number of pods (8)"로 남은 Pod를 evict | 모두 evict. GPU 반환 | **Job이 `BackoffLimitExceeded`로 Failed**. evict된 Pod 9개가 모두 실패로 집계됨 | ⚠️ 감지와 정리는 됨, 재실행 안 됨 [로그](../results/phase2-kai/n1-node-failure.md) |

> [!NOTE]
> KAI는 gang 단위로 장애를 감지하고 GPU를 반환했습니다. 하지만 batch/v1 Job에서는 evict된 Pod가 실패로 집계되어 `backoffLimit`을 넘깁니다. Job에 [`podFailurePolicy`](https://kubernetes.io/docs/concepts/workloads/controllers/job/#pod-failure-policy)를 넣어 `DisruptionTarget` condition을 `Ignore`로 처리하면 재시도될 가능성이 있지만, 이 저장소에서는 테스트하지 않았습니다. Kueue는 Pod를 evict하는 대신 Job을 suspend하므로 이 문제가 없었습니다.

### Fragmentation (F1): 스케줄러별 비교

단일 Pod Job 24개(GPU 1, 2, 4, 1 반복, 합계 48장)를 차례로 제출해 노드 8대(GPU 64장)에 배치합니다. 그 뒤 GPU 8장짜리 단일 Pod Job 2개를 제출합니다. 빈 GPU는 16장이므로, 작은 Pod를 모아 배치했다면 노드 2대가 통째로 비어 있어야 합니다. 스크립트: [scripts/f1-fragmentation.sh](../scripts/f1-fragmentation.sh)

| 구성 | 작은 Pod 배치 후 GPU 8장이 모두 빈 노드 | 노드별 빈 GPU | GPU 8장 Job 2개 | 판정 |
|---|---|---|---|---|
| Kueue, TAS 없는 flavor (배치는 kube-scheduler 기본 점수) | **0대** | 1, 0, 6, 0, 7, 2, 0, 0 | **0/2 Running** (빈 GPU 16장이 흩어짐) | ❌ [로그](../results/f1-fragmentation/f1-kueue-notas.md) |
| Kueue + TAS flavor | **2대** | 0, 0, 0, 0, 0, 0, 8, 8 | **2/2 Running** | ✅ [로그](../results/f1-fragmentation/f1-kueue-tas.md) |
| Volcano ([`binpack`](https://volcano.sh/en/docs/plugins/) 플러그인 기본 인자) | **0대** | 0, 6, 0, 0, 0, 7, 0, 3 | **0/2 Running** | ❌ [로그](../results/f1-fragmentation/f1-volcano.md) |
| Volcano (`binpack.resources: nvidia.com/gpu`, `nodeorder` 분산 점수 0) | **2대** | 8, 0, 0, 0, 0, 0, 8, 0 | **2/2 Running** | ✅ [로그](../results/f1-fragmentation/f1-volcano-binpack-gpu.md) [설정](../manifests/volcano/values-binpack-gpu.yaml) |
| KAI Scheduler (기본 설정) | **2대** | 0, 0, 0, 0, 0, 0, 8, 8 | **2/2 Running** | ✅ [로그](../results/f1-fragmentation/f1-kai.md) |

**Fragmentation 정리**
- **Kueue TAS와 KAI는 기본 설정만으로 GPU를 모아 배치했습니다.** Kueue TAS는 Pod 배치(노드 선택)를 Kueue가 직접 정하기 때문에, TAS가 없는 flavor와 결과가 완전히 달랐습니다.
- **TAS 없이 kube-scheduler에 배치를 맡기면** 기본 점수(`LeastAllocated`)가 Pod를 분산시킵니다. 그래서 빈 GPU 16장이 있어도 8장짜리 Pod가 들어가지 못했습니다. kube-scheduler의 `NodeResourcesFit` 점수 전략을 [`MostAllocated`](https://kubernetes.io/docs/concepts/scheduling-eviction/resource-bin-packing/)로 바꾸는 방법도 있습니다. 하지만 EKS에서는 kube-scheduler 설정을 바꿀 수 없어 별도 scheduler profile을 배포해야 합니다.
- **Volcano의 `binpack`은 기본 인자에 GPU가 없습니다.** 그래서 기본 설정으로는 GPU를 모아 주지 않았습니다. `binpack.resources`에 `nvidia.com/gpu`를 넣고 `nodeorder`의 `leastrequested`(분산 점수)를 0으로 바꾸자 Kueue TAS, KAI와 같은 결과가 나왔습니다. Volcano를 GPU 클러스터에 쓸 때는 이 설정이 필요합니다.

### Phase 3. 실제 GPU (g6.xlarge, NVIDIA L4 × 1, 2대)

[GPU Operator](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/index.html) v26.7.3(드라이버는 EKS AMI(Amazon Machine Image) 사용), [device plugin](https://github.com/NVIDIA/k8s-device-plugin) v0.20.2. 스크립트: [scripts/gen-gpu-job.sh](../scripts/gen-gpu-job.sh), [scripts/phase3-g3-sharing.sh](../scripts/phase3-g3-sharing.sh)

| ID | 시나리오 | 결과 | 판정 |
|---|---|---|---|
| [G1](test-scenarios.md#g1) | GPU Operator + device plugin으로 GPU 인식 | 노드 2대 모두 `nvidia.com/gpu: 1`, NVIDIA L4 23,034 MiB, driver 580.196.11. Pod 안 `nvidia-smi -L` 정상 | ✅ [로그](../results/phase3/g1-nvidia-smi.md) |
| [G2](test-scenarios.md#g2) | Kueue flavor `l4`(쿼터 GPU 2, TAS zone→hostname), Pod 2 × L4 1 Job 2개 | 첫 Job이 노드 2대에 하나씩 배치되어 서로 다른 GPU UUID(Universally Unique Identifier)로 실행. 두 번째 Job은 쿼터 대기 후 첫 Job이 끝나자 admit | ✅ [로그](../results/phase3/g2-kueue-l4-gang.md) |
| [G3a](test-scenarios.md#g3a) | device plugin [time-slicing](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/gpu-sharing.html)(replicas 4) | 노드 allocatable 1 → 4. `nvidia.com/gpu: 1` Pod 4개가 **같은 GPU UUID**로 실행. 메모리와 오류 격리는 없음 | ✅ (격리 없음 주의) [로그](../results/phase3/g3-gpu-sharing.md) |
| [G3b](test-scenarios.md#g3b) | KAI fractional GPU([`gpu-fraction: 0.5`](https://github.com/kai-scheduler/KAI-Scheduler/tree/main/docs/gpu-sharing)) | Pod 2개가 같은 L4에서 실행. KAI가 `kai-resource-reservation`에 reservation Pod를 띄워 GPU 1장을 잡고 나눔. 메모리 상한은 강제되지 않음 | ✅ [로그](../results/phase3/g3-gpu-sharing.md) |
| [G4](test-scenarios.md#g4) | [MIG](https://docs.nvidia.com/datacenter/tesla/mig-user-guide/)(`all-balanced`) + Kueue MIG 프로파일 쿼터 | On-Demand p4d(2b, 2d), p5·p5en(2a), p6-b300(2c) 모두 `InsufficientInstanceCapacity`(2026-12-29). p5 Spot 1대 확보(H100 80GB x8, `mig.capable=true` 확인). 그러나 스크립트가 이전 설정의 `mig.config.state=success`를 보고 30초 만에 넘어가 MIG resource가 생기기 전에 끝남(수정 완료: MIG resource가 나타날 때까지 대기). 이후 사용자 요청으로 보류 | **보류** [스크립트](../scripts/phase3-g4-mig.sh) [용량 확인 방법](gpu-capacity-check.md) |

> [!NOTE]
> Kueue는 GPU를 나누지 않습니다. time-slicing이나 MIG로 나뉜 resource(`nvidia.com/gpu` 복제본, `nvidia.com/mig-1g.5gb` 등)를 **쿼터로 세기만** 합니다. 소수 단위 요청(0.5장)을 스케줄러가 직접 다루는 것은 이 저장소에서 비교한 것 중 KAI뿐입니다.

> [!NOTE]
> [V9](test-scenarios.md#v9)는 batch/v1 Job + PodGroup으로 돌렸습니다. Volcano 자체 Job(`batch.volcano.sh/v1alpha1` Job)에는 [`policies`](https://volcano.sh/en/docs/vcjob/)(`event: PodEvicted`, `action: RestartJob`)가 있어서 Pod 하나가 evict되면 Job 전체를 다시 시작하게 할 수 있습니다. 이 저장소에서는 시험하지 않았습니다.

### 컨테이너 이미지 다운로드 (I1)

10.2GB 학습 이미지를 이미지가 없는 새 노드(m5.xlarge, gp3)에서 동시에 받았습니다. 자세한 조건과 해석은 [image-pull.md](image-pull.md#측정-결과-i1)에 있습니다.

| ID | 시나리오 | 결과 | 판정 |
|---|---|---|---|
| [I1a](test-scenarios.md#i1a) | 노드 1대만 받기(8.5GB, AZ마다 1대) | 219~221초. 기존 노드 1대만 296초 | ✅ [로그](../results/i1-image-pull/i1-image-pull-cold.md) |
| [I1b](test-scenarios.md#i1b) | public ECR + NAT gateway, 노드 8~128대 동시 | 아래 표 | ⚠️ 32대부터 늘어짐 [로그](../results/i1-image-pull/i1-image-pull-scale.md) |
| [I1b-vpce](test-scenarios.md#i1b-vpce) | private ECR + VPC endpoint, 노드 8~128대 동시 | 아래 표 | ✅ 노드 수와 무관 [로그](../results/i1-image-pull/i1-image-pull-scale-vpce.md) |
| [I1c](test-scenarios.md#i1c) | 이미 받아 둔 노드 8대에서 다시 시작 | 1초 이내 | ✅ [로그](../results/i1-image-pull/i1-image-pull-cold.md) |

[I1b](test-scenarios.md#i1b): 최소·p50·p90은 Pod마다 잰 "Pod 생성 → 컨테이너 시작" 시간(초)입니다. **gang 시작**은 첫 Pod 생성부터 마지막 컨테이너 시작까지(초)입니다.

| 노드 수 | NAT gateway: 최소 | p50 | p90 | **gang 시작** | VPC endpoint: 최소 | p50 | p90 | **gang 시작** |
|---|---|---|---|---|---|---|---|---|
| 8 | 272 | 279 | 279 | **281** | 274 | 276 | 278 | **279** |
| 16 | 271 | 278 | 281 | **284** | 269 | 275 | 277 | **277** |
| 32 | 264 | 294 | 360 | **498** | 252 | 275 | 278 | **282** |
| 64 | 259 | 346 | 437 | **712** | 268 | 274 | 276 | **279** |
| 128 | 292 | 456 | 625 | **789** | 261 | 273 | 276 | **279** |

### 이미지 pull 개선 방법별 측정 (I2)

[image-pull.md](image-pull.md#방법별-측정-i2)의 "해결 방법"을 하나씩 켜고 새 노드 1대(P2P는 2대)에서 같은 10.2GB 이미지를 받았습니다. 노드는 m6i.xlarge(AZ 2a), 경로는 private ECR + VPC endpoint입니다. 값은 "Pod 생성 → 컨테이너 시작"입니다.

| ID | 방법 | 결과 | 판정 |
|---|---|---|---|
| [I2-1](test-scenarios.md#i2-1), 2 | 기준: m5.xlarge / m6i.xlarge, gp3 기본값 | 270s / 257s | 기준 [m5](../results/i2-pull-methods/m5.md) / [m6i](../results/i2-pull-methods/base.md) |
| [I2-3](test-scenarios.md#i2-3) | gp3 1000 MiB/s, 16000 IOPS | 148s | ✅ 1.7배 [로그](../results/i2-pull-methods/gp3hi.md) |
| [I2-4](test-scenarios.md#i2-4) | m6id.xlarge NVMe RAID0 | 195s | ✅ 1.3배 [로그](../results/i2-pull-methods/nvme.md) |
| [I2-5](test-scenarios.md#i2-5) | SOCI parallel pull + gp3 기본값 | 277s | ⚠️ 효과 없음(디스크 병목) [로그](../results/i2-pull-methods/soci.md) |
| [I2-6](test-scenarios.md#i2-6) | SOCI parallel pull + gp3 1000 MiB/s | **62s** | ✅ 4.1배 [로그](../results/i2-pull-methods/soci-hi.md) |
| [I2-7](test-scenarios.md#i2-7) | SOCI parallel pull + NVMe RAID0 | 201s | ✅ 1.3배 [로그](../results/i2-pull-methods/soci-nvme.md) |
| [I2-8](test-scenarios.md#i2-8), 9 | kubelet `serializeImagePulls` true / false, 큰 이미지 2개 | Pod 1개: 486s / 486s. Pod 2개: 260·488s / 421·550s | ⚠️ 한 Pod 안은 항상 차례로 [로그](../results/i2-pull-methods/serial.md), [로그](../results/i2-pull-methods/parallel.md) |
| [I2-10](test-scenarios.md#i2-10) | ECR pull through cache miss / hit | 255s / 264s | ⚠️ 시간은 그대로 [로그](../results/i2-pull-methods/ptc-miss.md) |
| [I2-11](test-scenarios.md#i2-11) | DaemonSet pre-pull | 노드 join 뒤 270s 동안 받고, 학습 Pod 0~1s | ✅ [로그](../results/i2-pull-methods/ds.md) |
| [I2-12](test-scenarios.md#i2-12) | Spegel 첫 노드 / 둘째 노드 | 260s / 254s(layer 46개 모두 peer에서) | ⚠️ 시간은 그대로 [로그](../results/i2-pull-methods/spegel.md) |
| [I2-13](test-scenarios.md#i2-13) | Dragonfly 첫 노드 / 둘째 노드 | 363s / 428s(10.4GB 모두 peer에서) | ⚠️ 느려짐 [로그](../results/i2-pull-methods/df.md) |
| [I2-14](test-scenarios.md#i2-14) | Bottlerocket(캐시 없음) | 230s | ✅ 1.1배 [로그](../results/i2-pull-methods/br.md) |
| [I2-14b](test-scenarios.md#i2-14b) | Bottlerocket + EBS snapshot data volume | 컨테이너 5s, 첫 `import torch` 75.3s(다 받은 노드 2.1s) | ✅ 시작은 즉시, 첫 읽기 느림 [로그](../results/i2-pull-methods/br.md) |
| [I2-14c](test-scenarios.md#i2-14c) | 14b + Fast Snapshot Restore | 컨테이너 0s, 첫 `import torch` 6.2s | ✅ [로그](../results/i2-pull-methods/br.md) |
| [I2-15](test-scenarios.md#i2-15) | SOCI lazy loading(index manifest v2) | 컨테이너 10s, 첫 `import torch` 17.1s | ✅ 시작은 빠름, 첫 읽기 느림 [로그](../results/i2-pull-methods/soci-lazy.md) |
| [I2-16](test-scenarios.md#i2-16) | slim image(3.07GB) | 67s | ✅ 3.8배 [로그](../results/i2-pull-methods/slim.md) |
| [I2-17](test-scenarios.md#i2-17) | weight 10 GiB: `aws s3 cp` / Mountpoint for Amazon S3 / FSx for Lustre 첫·다음 | 68s / **9s** / 63s·18s | ✅ [로그](../results/i2-pull-methods/weights.md) |

### 이미지 pull 단계별 시간 (I3)

EC2 m6i.xlarge(AL2023, containerd 2.3.7 `ctr`)에서 같은 10.21GB 이미지의 pull을 단계별로 나눠 쟀습니다. 해석은 [image-pull.md](image-pull.md#단계별-시간-i3)에 있습니다.

| 단계 | gp3 125 MiB/s | gp3 1000 MiB/s |
|---|---|---|
| 네트워크만 | 62.7s | 62.0s |
| 다운로드 + content store 저장 | **77.6s** | 66.6s |
| unpack(압축 해제 + snapshot 쓰기) | **210.5s** | **171.9s** |
| 압축 해제만(코어 1개) | 132.1s | 132.5s |
| 디스크 쓰기만(19,085 MiB) | **151.6s** | 62.7s |
| 한 번에 pull | 280.9s | 231.4s |

[I3](test-scenarios.md#i3): 기본 gp3에서는 디스크, 1000 MiB/s에서는 압축 해제가 병목입니다. [로그](../results/i3-pull-stages/stages.md)

### Phase 4. KWOK 대규모 (가짜 노드 192대, GPU 1,536장)

KWOK 가짜 노드 192대(노드당 GPU 8장, H100 flavor 128대 / A100 flavor 64대, H100 block 4개 × rack 8개, A100 block 2개 × rack 8개, rack당 노드 4대. 생성 로그에서는 Ready 190대, Unknown 2대), 팀 16개. Workload 크기는 Pod 1/2/4/8개 x GPU 8장 = 50/25/15/10%, 우선순위 low 30 / normal 60 / high 10%, seed 42로 고정했습니다.

> [!WARNING]
> Pod 실행 시간은 KWOK annotation으로 60~300초를 주었지만 **그보다 빨리 끝났습니다.** Workload 2,000개(평균 GPU 19.2장, 평균 180초)는 GPU 1,536장으로 약 75분이 걸려야 하는데 10분 안에 거의 다 끝났습니다. 그래서 아래 [L1](test-scenarios.md#l1)과 [L5](test-scenarios.md#l5)는 GPU 용량보다 **스케줄러가 Job을 얼마나 빨리 받아서 bind하는지(처리량)** 를 본 결과입니다. "Running Pod의 GPU 합계"도 순간값이라 활용률 비교에 쓰지 않았습니다.

| ID | 시나리오 | 결과 | 판정 |
|---|---|---|---|
| [L1](test-scenarios.md#l1) | Kueue. Workload 2,000개 일괄 제출, `waitForPodsReady.blockAdmission: true` | 600초 동안 54개만 admit(p50 328초). blockAdmission은 앞 Workload의 Pod가 모두 Ready될 때까지 **다음 admission을 막으므로** 사실상 한 번에 하나씩 처리 | ❌ 대규모에서는 쓰면 안 됨 [로그](../results/phase4-kwok/l1-bulk-submit-blockadmission.md) |
| [L1](test-scenarios.md#l1) | Kueue. 같은 제출, `blockAdmission: false` | 60초에 238개 admit(초당 4.0개), GPU 쿼터 1,416 / 1,536 사용. 600초에 1,969개(p50 217초, p99 577초). 선점 사유: 같은 ClusterQueue 안, Cohort reclaim, Fair Sharing | ✅ [로그](../results/phase4-kwok/l1-bulk-submit.md) |
| [L2](test-scenarios.md#l2) | Kueue. low 400개로 채운 뒤 high 150개 제출 | 30초 안에 high 137 / 150 admit, low 124개 선점. 90초에 150 / 150 | ✅ [로그](../results/phase4-kwok/l2-preemption-storm.md) |
| [L4](test-scenarios.md#l4) | Kueue TAS. `required: rack` Job 300개(rack = 노드 4대 = GPU 32장) | 60초에 265개 admit(초당 4.4개, p50 13초). Pod 8개(GPU 64장) Job은 rack 하나에 안 들어가므로 Pending이 맞음. 1회차에 1개, 재현에서 2개 Job이 rack 두 개에 걸쳐 있었음. **원인은 KWOK 가짜 Pod가 몇 초 만에 끝나는 것**이었음: 두 Job 모두 Pod 하나가 첫 admission 직후 `Succeeded`로 끝난 뒤 Workload가 선점(Fair Sharing, Cohort reclaim)되고 다시 admit됐음. 이미 끝난 Pod는 Job의 완료 수에 남고, 나머지 Pod만 새 topology(다른 rack)에 배치됨. 현재 admission의 topologyAssignment는 rack 하나였음 | ✅ TAS 위반 아님(KWOK 인공물). 실제 학습에서는 Pod가 개별로 먼저 끝나는 일이 드묾 [1회차](../results/phase4-kwok/l4-tas-at-scale-run1.md) [재현과 분석](../results/phase4-kwok/l4-tas-at-scale.md) |
| [L5](test-scenarios.md#l5) | 같은 Workload 2,000개를 Kueue / KAI / Volcano로 각각 제출 | 아래 표 | 아래 표 |

[L5](test-scenarios.md#l5): Job 생성 → Job의 Pod 전부 bind(`spec.nodeName`)까지 걸린 시간입니다. "완료됐지만 Pod 기록 없음"은 측정 시점에 Pod가 이미 지워져 시간을 잴 수 없었던 Job입니다.

| 스케줄러 | 60초 후 전체 bind | 600초 후 전체 bind (+ Pod 기록 없음) | 600초 시점 p50 / p90 / p99 | 비고 |
|---|---|---|---|---|
| Kueue (+ kube-scheduler) | 207 | 1,986 (+0) | 226 / 502 / 577초 | [로그](../results/phase4-kwok/l5-kueue.md) |
| KAI Scheduler | 194 | 1,858 (+58) | 322 / 531 / 571초 | binder 기본 메모리 limit 200Mi에서 OOMKilled 15회로 멈춤([로그](../results/phase4-kwok/l5-kai-binder-oom.md)). binder 1Gi/2Gi, scheduler 2Gi/4Gi로 올린 뒤 결과 [로그](../results/phase4-kwok/l5-kai.md) |
| Volcano | 249 | 1,696 (+279) | 180 / 347 / 428초 | p50은 Pod 기록 없는 279개를 뺀 값이라 짧게 나옴 [로그](../results/phase4-kwok/l5-volcano.md) |

- 세 스케줄러 모두 2,000개를 10분 안에 거의 다 처리했습니다(Pod 기록 없는 Job 포함 Kueue 99%, KAI 96%, Volcano 99%). 이 규모에서는 처리량 차이가 결정적이지 않습니다.
- **KAI는 기본 설정으로는 이 규모를 못 버텼습니다.** binder resource를 `Config` CR(`kai-config`)의 `spec.binder.service.resources`로 올려야 합니다.
- **Kueue는 `waitForPodsReady.blockAdmission`을 꺼야 합니다.** 켜면 54 / 2,000이었습니다.
- 큐 설정은 스케줄러마다 다릅니다(Kueue ClusterQueue nominalQuota + Cohort, KAI Queue quota + overQuotaWeight, Volcano Queue deserved + capability). 공정성 결과는 비교하지 않았습니다.
