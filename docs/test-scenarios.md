# 테스트 시나리오 상세

[← README](../README.md) · 계획: [test-plan.md](test-plan.md) · 결과: [test-results.md](test-results.md)

> [!NOTE]
> 이 문서는 테스트마다 **무엇을, 몇 개, 어떤 순서로 만들고 무엇을 쟀는지**를 정리합니다. 내용은 실제로 실행한 스크립트([scripts/](../scripts/)), 매니페스트([manifests/](../manifests/)), 노드 정의([infra/](../infra/)), 원본 로그([results/](../results/))에서 가져왔습니다.
> - [test-plan.md](test-plan.md)는 실행 전에 세운 **계획**입니다. 실제로 실행한 내용과 다른 곳이 있습니다.
> - [test-results.md](test-results.md)는 **결과와 판정**입니다. 이 문서의 각 절 끝에 해당 결과로 가는 링크가 있습니다.
> - 파일에서 확인할 수 없는 내용은 "(파일에서 확인 못 함)"으로 적었습니다.

## 목차

- [공통 사항](#공통-사항): 가짜 GPU(Graphics Processing Unit) 노드, 분산 학습 Job, 스케줄러별 gang 표현
- Phase 0. 기본 kube-scheduler: [S0](#s0)
- Phase 1. Kueue: [S1](#s1) · [S2](#s2) · [S3](#s3) · [S4](#s4) · [S5a](#s5a) · [S5b](#s5b) · [S5c](#s5c) · [S6](#s6) · [S6b](#s6b) · [S7](#s7) · [S7b](#s7b) · [S8](#s8) · [S9](#s9) · [S10a](#s10a) · [S10b](#s10b) · [S11](#s11)
- Phase 2-1. Volcano: [V0](#v0) · [V2](#v2) · [V3](#v3) · [V4](#v4) · [V5](#v5)
- Phase 2-2. KAI Scheduler: [K0](#k0) · [K2](#k2) · [K3](#k3) · [K4](#k4) · [K5](#k5)
- 실행 중 우선순위 올리기: [K9](#k9) · [V9](#v9) · [K11](#k11) · [V11](#v11)
- Phase 2-3. Kueue + Volcano: [KV1](#kv1) · [KV2](#kv2) · [KV3](#kv3) · [KV4](#kv4)
- 스케줄러별 비교: [N1](#n1) · [F1](#f1)
- Phase 3. 실제 GPU: [G1](#g1) · [G2](#g2) · [G3a](#g3a) · [G3b](#g3b) · [G4](#g4)
- 이미지 다운로드: [I1a](#i1a) · [I1b](#i1b) · [I1b-vpce](#i1b-vpce) · [I1c](#i1c) · [I2-1 ~ I2-17](#i2-공통) · [I3](#i3)
- Phase 4. KWOK(Kubernetes WithOut Kubelet) 대규모: [L1](#l1) · [L2](#l2) · [L4](#l4) · [L5](#l5) (L3은 실행하지 않음)

## 공통 사항

### 가짜 GPU 노드 (Phase 0~2, F1)

- Amazon EKS(Amazon Elastic Kubernetes Service) 1.35, ap-northeast-2. node group `fake-gpu`: m5.xlarge 8대([infra/cluster.yaml](../infra/cluster.yaml)), taint `role=fake-gpu:NoSchedule`
- [scripts/patch-fake-gpu.sh](../scripts/patch-fake-gpu.sh)가 노드마다 `status.capacity`에 `nvidia.com/gpu: 8`을 넣습니다. GPU 합계 64장입니다.
- 토폴로지 label(노드 이름 순): 노드 2대마다 `topology.example.com/rack` 하나(rack-0~3), rack 2개마다 `topology.example.com/block` 하나(block-0, block-1). 즉 rack = GPU 16장, block = GPU 32장입니다.

> [!NOTE]
> **가짜 GPU 노드**: 스케줄러는 `nvidia.com/gpu` 숫자만 보므로 쿼터, 선점, gang 동작을 확인할 수 있습니다. 실제 GPU 연산은 하지 않습니다.

### 분산 학습 Job ([scripts/gen-dist-job.sh](../scripts/gen-dist-job.sh))

Phase 0~2, F1, Phase 4의 부하는 모두 이 스크립트가 만든 **batch/v1 Job** 입니다.

- `completionMode: Indexed`, `parallelism` = `completions` = Pod 수(`REPLICAS`). Pod마다 `nvidia.com/gpu`를 `GPU`장 요청합니다(CPU(Central Processing Unit) 10m, memory 16Mi).
- 같은 이름의 headless Service를 함께 만듭니다(Phase 4는 `NO_SVC=1`로 만들지 않음).
- 컨테이너(busybox)는 모든 peer Pod의 DNS(Domain Name System) 이름이 조회될 때까지 기다린 뒤(rendezvous) `DURATION`초 동안 sleep합니다. 그래서 **일부 Pod만 뜨면 GPU를 잡은 채 진행하지 않습니다.**
- `backoffLimit` 기본값은 0입니다(`BACKOFF_LIMIT`로 바꿈). `restartPolicy: Never`.
- "Job 1개" = Job 오브젝트 1개입니다. 예를 들어 "Pod 2 × GPU 8 Job"은 Pod 2개가 각각 GPU 8장을 요청하는 Job 1개(GPU 16장)입니다.

### 스케줄러별 gang 표현

| 스케줄러 | Job에 붙이는 것 | gang 단위 |
|---|---|---|
| 기본 kube-scheduler | 없음 | 없음(Pod 하나씩 배치) |
| [Kueue](https://kueue.sigs.k8s.io/docs/overview/) | Job label `kueue.x-k8s.io/queue-name`(LocalQueue), `kueue.x-k8s.io/priority-class`(WorkloadPriorityClass) | Kueue가 Job마다 Workload를 만들고 Job 전체를 한 번에 admission. Pod 배치는 kube-scheduler |
| [Volcano](https://volcano.sh/en/docs/) | [PodGroup](https://volcano.sh/en/docs/podgroup/)(`scheduling.volcano.sh/v1beta1`)을 먼저 만듦: `minMember` = Pod 수, `queue`, `priorityClassName`, `minResources`. Pod annotation `scheduling.k8s.io/group-name`, `schedulerName: volcano` | PodGroup(Pod 단위 gang bind) |
| [KAI Scheduler](https://github.com/kai-scheduler/KAI-Scheduler) | Job annotation `kai.scheduler/batch-min-member` = Pod 수, Job·Pod label `kai.scheduler/queue`, `schedulerName: kai-scheduler`, Pod `priorityClassName` | KAI pod-grouper가 자동으로 만드는 PodGroup(`pg-<job>-<uid>`) |
| Kueue + Volcano | Kueue label + Volcano PodGroup(queue `kueue-admitted`) | Kueue가 admission, Volcano가 Pod 단위 gang bind |

<a id="queue-config"></a>
### 큐 구성 (fake-gpu 노드, Phase 1~2)

| | Kueue ([manifests/kueue/](../manifests/kueue/)) | Volcano ([manifests/volcano/](../manifests/volcano/)) | KAI ([manifests/kai/](../manifests/kai/)) |
|---|---|---|---|
| 팀 A / B / C 보장량 | [ClusterQueue](https://kueue.sigs.k8s.io/docs/concepts/cluster_queue/) `nominalQuota` 32 / 16 / 16, [Cohort](https://kueue.sigs.k8s.io/docs/concepts/cohort/) `gpu-pool` | Queue `deserved` 32 / 16 / 16 | Queue `quota` 32 / 16 / 16, 부모 Queue `gpu-pool`(quota 64) |
| 상한 | 없음(Cohort 안에서 빌려 쓰기) | `capability` 64, `reclaimable: true` | `limit` 64, `overQuotaWeight` 1 |
| 선점 설정 | `withinClusterQueue: LowerPriority`, `reclaimWithinCohort: Any`, `borrowWithinCohort: LowerPriority(maxPriorityThreshold 500)`, [Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/fair_sharing/) weight 1 | action `enqueue, allocate, preempt, reclaim, backfill`, plugin `priority, gang, conformance, drf, predicates, capacity, nodeorder, binpack` | 기본 설정 |
| 우선순위 | [WorkloadPriorityClass](https://kueue.sigs.k8s.io/docs/concepts/workload_priority_class/) high 1000 / normal 500 / low 100 | PriorityClass vc-high 1000 / vc-normal 500 / vc-low 100 | KAI 기본 PriorityClass `train`(50) = low·normal, `build-preemptible`(75) = high, `build`(100) |
| namespace | team-a, team-b, team-c (S5c·KV1은 team-x) | vc-a, vc-b, vc-c | kai-a, kai-b, kai-c |

Kueue 공통 설정([manifests/kueue/values.yaml](../manifests/kueue/values.yaml)): [`waitForPodsReady`](https://kueue.sigs.k8s.io/docs/tasks/manage/setup_wait_for_pods_ready/) `timeout: 2m`, `recoveryTimeout: 1m`, requeue backoff 30~300초, Fair Sharing `preemptionStrategies: [LessThanOrEqualToFinalShare, LessThanInitialShare]`. `blockAdmission`은 Phase 1 초기 테스트에서 `true`, Phase 4부터 `false`입니다(values.yaml 주석). Phase 1 각 테스트가 어느 값으로 돌았는지는 (파일에서 확인 못 함).

---

## Phase 0. 기본 kube-scheduler

<a id="s0"></a>
### S0. 분산 학습 Job 2개 동시 제출

- **목적**: gang 기능이 없는 기본 kube-scheduler에서 GPU를 붙잡고 노는 Pod, deadlock이 생기는지 봅니다.
- **환경**: 가짜 GPU 노드 8대(GPU 64장), 기본 kube-scheduler. namespace `baseline`
- **부하**: batch/v1 Job 2개(`job-a`, `job-b`). 두 가지 조건을 따로 실행했습니다.
  - Pod 5개 × GPU 8 = Job당 40장(합계 80장)
  - Pod 10개 × GPU 4 = Job당 40장(합계 80장)
  - `DURATION=600`, 우선순위와 큐 없음
- **절차**: `./scripts/phase0-baseline.sh`(기본 `REPLICAS=5 GPU=8`), `REPLICAS=10 GPU=4 ./scripts/phase0-baseline.sh`. 시행마다 정리 → 두 Job을 동시에 `kubectl apply` → 45초 대기 → 측정. 5회(`TRIALS=5`) 반복합니다.
- **측정 / 판정**: Job별 Running Pod 수와 로그의 "rendezvous done" 수
  - deadlock: 두 Job 모두 rendezvous 미완료
  - partial: 한 Job만 실행, 다른 Job의 Running Pod가 GPU를 붙잡음
  - clean: 노는 GPU 없음
- **결과**: Pod 5 × GPU 8은 partial 5/5, Pod 10 × GPU 4는 deadlock 2/5. [r5g8](../results/phase0/s0-summary-r5g8.md) · [r10g4](../results/phase0/s0-summary-r10g4.md) · [test-results](test-results.md#phase-0-기준선-기본-kube-scheduler만-사용)

---

## Phase 1. Kueue v0.21.2

공통: 가짜 GPU 노드 8대, 위 [큐 구성](#queue-config)의 Kueue 열. 스크립트 [scripts/phase1-kueue.sh](../scripts/phase1-kueue.sh) `<id>`. 제출은 모두 batch/v1 Job이고, 따로 적지 않으면 `DURATION=900`, `backoffLimit: 0`입니다. 측정은 ClusterQueue 사용량(`flavorsUsage`)과 Workload condition(Admitted, Preempted, Evicted와 reason)을 찍은 snapshot입니다.

<a id="s1"></a>
### S1. ClusterQueue 쿼터

- **목적**: 팀이 쿼터보다 많이 제출하면 쿼터만큼만 실행되는지 봅니다.
- **부하**: Job 8개, 모두 Pod 2 × GPU 8(16장), priority normal
  - team-a 4개(64장 = 쿼터 32의 2배), team-b 2개(32장), team-c 2개(32장)
- **절차**: `./scripts/phase1-kueue.sh s1`. 8개를 동시에 제출 → 60초 뒤 snapshot
- **판정**: A 32 / B 16 / C 16만 Admitted, 나머지 Pending이면 ✅
- **결과**: 기대대로. [로그](../results/phase1/s1-quota.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s2"></a>
### S2. 같은 ClusterQueue 안의 우선순위 선점

- **목적**: 같은 팀에서 high Job이 low Job을 선점하는지 봅니다.
- **부하**: 모두 Pod 2 × GPU 8
  - b-1, c-1(normal): 팀 B, C가 쿼터를 채워 빌려 줄 GPU를 없앰
  - a-low-1, a-low-2(low): 팀 A 쿼터 32를 채움
  - a-high-1(high)
- **절차**: `./scripts/phase1-kueue.sh s2`. b-1, c-1, a-low-1, a-low-2 제출 → 45초 → snapshot → a-high-1 제출 → 60초 → snapshot
- **판정**: low 하나가 `Preempted: InClusterQueue`, high Admitted, 다른 팀 영향 없음이면 ✅
- **결과**: 기대대로. [로그](../results/phase1/s2-priority-preemption.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s3"></a>
### S3. Cohort 빌려 쓰기와 회수

- **목적**: 빌려 쓴 쿼터를 원래 팀이 제출하면 회수되는지 봅니다.
- **부하**: a-1~a-4(Pod 2 × GPU 8, normal, 합계 64장), b-1(Pod 2 × GPU 8, normal)
- **절차**: `./scripts/phase1-kueue.sh s3`. a-1~a-4를 2초 간격으로 제출 → 45초 → snapshot(A가 32장을 빌림) → b-1 제출 → 60초 → snapshot
- **판정**: A의 Job 하나가 `Preempted: InCohortReclamation`, B Admitted이면 ✅
- **결과**: 기대대로. [로그](../results/phase1/s3-borrow-reclaim.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s4"></a>
### S4. Fair Sharing

- **목적**: 비어 있는 팀 C의 16장을 A, B가 경쟁할 때, 먼저 제출한 A가 독차지하지 않는지 봅니다.
- **부하**: Pod 1 × GPU 8, `DURATION=90`, normal인 Job 24개. a-1~a-12(team-a), b-1~b-12(team-b). team-c는 비움
- **절차**: `./scripts/phase1-kueue.sh s4`. A 12개 동시 제출 → 30초 → B 12개 동시 제출 → B 제출 30초, 120초, 240초 뒤 snapshot, 마지막에 ClusterQueue `weightedShare` 출력
- **판정**: 빌린 16장이 A, B에 고르게(8 / 8) 나뉘면 ✅
- **결과**: A 8 / B 8, A의 Job 하나가 `Preempted: InCohortFairSharing`. [로그](../results/phase1/s4-fair-sharing.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s5"></a><a id="s5a"></a>
### S5a. S0과 같은 Job을 Kueue로

- **목적**: Job 단위 admission이 S0의 deadlock을 없애는지 봅니다.
- **부하**: team-a에 job-a, job-b(Pod 5 × GPU 8 = 40장, normal, `DURATION=120`) 2개 동시 제출
- **절차**: `./scripts/phase1-kueue.sh s5`(S5a와 S5b를 이어서 실행). 60초 뒤 snapshot, Pod 배치, rendezvous 로그
- **판정**: 하나는 Admitted(Pod 5개 Running), 하나는 Pending(Pod 없음)이면 ✅
- **결과**: 기대대로. [로그](../results/phase1/s5-gang.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s5b"></a>
### S5b. 쿼터는 있지만 실제 노드가 부족할 때 (TAS flavor)

- **목적**: 쿼터(64)보다 실제 노드 용량(56)이 작을 때 `waitForPodsReady`가 evict 후 재대기시키는지 봅니다.
- **환경**: 가짜 GPU 노드 1대를 cordon(실제 GPU 56장). flavor `fake-gpu`는 [TAS(Topology-Aware Scheduling)](https://kueue.sigs.k8s.io/docs/concepts/topology_aware_scheduling/) Topology(`block → rack → hostname`)가 연결된 flavor입니다.
- **부하**: team-a에 big-1(Pod 8 × GPU 8 = 64장, normal, `DURATION=120`) 1개
- **절차**: S5a에 이어서 cordon → 제출 → 60초, 180초 뒤 snapshot과 Workload 이벤트 → uncordon
- **판정**: 기대는 Admitted → timeout(2분) 후 Evicted(PodsReadyTimeout) → 재대기
- **결과**: TAS가 admission 자체를 거부해서 Pod를 만들지 않음(기대보다 좋음). [로그](../results/phase1/s5-gang.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s5c"></a>
### S5c. TAS가 없는 flavor에서 waitForPodsReady

- **목적**: S5b에서 확인하지 못한 `waitForPodsReady` timeout 동작을 봅니다.
- **환경**: [manifests/kueue/03-notas.yaml](../manifests/kueue/03-notas.yaml) 적용. TAS 없는 flavor `fake-gpu-notas`, Cohort 밖 ClusterQueue `cq-notas`(GPU 64), namespace team-x. 노드 1대 cordon(실제 GPU 56장)
- **부하**: big-1(Pod 8 × GPU 8, normal, `DURATION=600`) 1개
- **절차**: `./scripts/phase1-kueue.sh s5c`. 제출 → 60초 snapshot(Pod 7 Running + 1 Pending 기대) → 100초 더(160초) snapshot, Workload 이벤트, `requeueState` → uncordon
- **판정**: timeout 뒤 `EvictedDueToPodsReadyTimeout`, Pod 삭제, 재대기이면 동작은 맞음. timeout 동안 GPU가 놀면 ⚠️
- **결과**: 동작했지만 2분 동안 GPU 56장이 놂, requeue count=1. [로그](../results/phase1/s5c-wait-for-pods-ready.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s6"></a>
### S6. TAS required / preferred

- **목적**: TAS `required` 조건대로 rack, block 안에 배치하고, 안 들어가면 Pending으로 두는지 봅니다.
- **부하**: Pod annotation `kueue.x-k8s.io/podset-required-topology` 또는 `podset-preferred-topology`
  - tas-rack-req: team-a, Pod 2 × GPU 8, high, required=rack(16장, rack 하나에 맞음)
  - tas-rack-req-big: team-b, Pod 3 × GPU 8, high, required=rack(24장, rack 하나에 안 맞음)
  - tas-block-req: team-a, Pod 4 × GPU 8, normal, required=block(32장)
  - tas-rack-pref: team-c, Pod 2 × GPU 8, normal, preferred=rack
  - 모두 `DURATION=600`
- **절차**: `./scripts/phase1-kueue.sh s6`. rack-req, rack-req-big 제출 → 20초 → block-req → 20초 → rack-pref → 60초 → snapshot, Pod별 노드·block·rack
- **판정**: rack-req는 rack 하나, block-req는 block 하나, rack-req-big은 `TopologyPlacementFailed`로 Pending이면 ✅
- **결과**: 기대대로. [로그](../results/phase1/s6-tas.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s6b"></a>
### S6b. TAS preferred가 rack 하나를 넘을 때

- **목적**: `preferred=rack`인데 rack 하나에 안 들어가면 가까운 곳에 최소한으로 나누는지 봅니다.
- **부하**: tas-pref-3(team-a, Pod 3 × GPU 8 = 24장), tas-pref-5(team-b, Pod 5 × GPU 8 = 40장). 둘 다 normal, preferred=rack, `DURATION=600`
- **절차**: `./scripts/phase1-kueue.sh s6b`. tas-pref-3 → 20초 → tas-pref-5 → 60초 → snapshot, 배치
- **판정**: tas-pref-3은 같은 block 안 rack 2개, tas-pref-5는 block 하나 전체 + 나머지면 ✅
- **결과**: 기대대로. [로그](../results/phase1/s6b-tas-preferred.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s7"></a>
### S7. Kueue를 거치지 않은 GPU Pod와의 경합

- **목적**: Kueue가 admission한 뒤 kube-scheduler가 bind하기 전에 Kueue 밖 Pod가 자리를 가져가 gang이 깨지는지 봅니다.
- **부하**: team-a big-1(Pod 8 × GPU 8 = 64장, normal, TAS flavor) 1개 + team-b의 일반 Pod `rogue-1`(batch/v1 Job이 아닌 Pod, GPU 8, `sleep 600`) 1개
- **절차**: `./scripts/phase1-kueue.sh s7`. 시행마다 big-1 제출 직후 rogue-1 생성 → 40초 → Running/Pending 수. 3회(`TRIALS=3`)
- **판정**: Kueue Job Pod가 일부만 Running이고 일반 Pod가 Running이면 gang이 깨진 것(❌)
- **결과**: 3회 모두 Pod 7개 Running, 1개 Pending. [로그](../results/phase1/s7-race-non-kueue-pod.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s7b"></a>
### S7b. ValidatingAdmissionPolicy로 Kueue 밖 GPU Pod 차단

- **목적**: S7의 대책으로 [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/)가 Kueue 밖 GPU Pod만 막는지 봅니다.
- **환경**: [manifests/kueue/04-deny-gpu-without-queue.yaml](../manifests/kueue/04-deny-gpu-without-queue.yaml): `nvidia.com/gpu`를 요청하는 Pod는 label `kueue.x-k8s.io/cluster-queue-name`이 있어야 생성됨(시스템 namespace 제외)
- **부하**: S7과 같음(big-1 + rogue-1), 1회
- **절차**: `./scripts/phase1-kueue.sh s7b`. 정책 적용 → 5초 → big-1 제출 → rogue-1 생성 시도(출력 기록) → 40초 → Kueue Pod label 확인, snapshot → 정책 삭제
- **판정**: rogue-1은 `denied`, big-1 Pod 8개 Running이면 ✅
- **결과**: 기대대로. [로그](../results/phase1/s7b-deny-non-kueue-gpu-pod.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s8"></a>
### S8. 실행 중 노드 장애 (drain)

- **목적**: 실행 중 노드 하나가 빠지면 Kueue가 Workload 전체를 정리하고, 노드가 돌아오면 다시 실행하는지 봅니다.
- **부하**: team-a big-1(Pod 8 × GPU 8 = 64장, normal, `DURATION=900`, `backoffLimit: 6`) 1개
- **절차**: `./scripts/phase1-kueue.sh s8`. 제출 → 40초 → snapshot → big-1 Pod 하나가 있는 노드를 `kubectl drain --pod-selector=job-name=big-1` → 30초, 90초 뒤 snapshot → uncordon → 60초 → snapshot
- **판정**: `recoveryTimeout`(1분) 안에 Workload 전체 evict, 노드 부족 동안 재admission 보류, uncordon 후 8개 Running이면 ✅
- **결과**: `Evicted: NodeFailures`로 전체 evict 후 재실행. [로그](../results/phase1/s8-node-failure.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s9"></a>
### S9. Job의 priority-class label 변경

- **목적**: 외부 controller가 Job label만 바꿔서 실행 중에 우선순위를 바꿀 수 있는지 봅니다.
- **부하**: 모두 Pod 2 × GPU 8, normal로 시작
  - b-1, c-1: 팀 B, C 쿼터를 채움
  - a-1, a-2: 팀 A 쿼터 32를 채움
  - a-3: 30초 뒤 제출, Pending
  - a-4: 뒷부분에서 제출
- **절차**: `./scripts/phase1-kueue.sh s9`
  1. a-3을 `kueue.x-k8s.io/priority-class=high`로 바꿈 → 60초 → snapshot, Workload `spec.priority`
  2. Admitted된 a-3을 low로 바꾸고 a-4 제출 → 60초 → snapshot
- **판정**: 1단계에서 a-3이 a-1 또는 a-2를 선점하고, 2단계에서 a-4가 a-3을 선점하면 ✅
- **결과**: priority 500→1000→100으로 바뀌고 선점에 반영. [로그](../results/phase1/s9-priority-label-change.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s10"></a><a id="s10a"></a>
### S10a. alpha PreemptionConfig: 최소 실행 시간

- **목적**: 실행한 지 120초가 안 된 Workload를 선점에서 보호할 수 있는지 봅니다.
- **환경**: `./scripts/phase1-kueue.sh s10`이 Helm으로 feature gate `ConfigurablePreemptions`, `ConfigurablePreemptionLimits`와 `enableAlphaAPIs`를 켭니다. cq-team-a를 `withinClusterQueue: Never`로 바꾸고 [PreemptionConfig `min-exec-120s`](../manifests/kueue-alpha/preemption-config.yaml)(`timeConstraints.execution.minSeconds: 120`)를 annotation으로 연결합니다. 끝나면 되돌립니다.
- **부하**: 모두 Pod 2 × GPU 8. b-1, c-1(normal), a-old(low), a-new(low, a-old 150초 뒤), a-high-1, a-high-2(high)
- **절차**: a-old → 150초 → a-new → 15초 → snapshot → a-high-1 → 40초 → snapshot → a-high-2 → 30초, 120초 뒤 snapshot, 선점 이벤트
- **판정**: a-high-1이 a-old만 선점하고, a-high-2는 a-new가 120초를 넘긴 뒤에 선점하면 ✅
- **결과**: 기대대로(`ConfigurablePreemption`). [로그](../results/phase1/s10a-min-exec-time.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s10b"></a>
### S10b. alpha PreemptionLimit: 300초에 선점 1회

- **목적**: 일정 시간 동안 선점 횟수를 제한할 수 있는지 봅니다.
- **환경**: S10a 설정 + [PreemptionLimit `one-per-5min`](../manifests/kueue-alpha/preemption-limit.yaml)(Global, `limit: 1`, `windowSeconds: 300`)
- **부하**: b-1, c-1(normal), a-low-1, a-low-2(low), a-high-1, a-high-2(high). 모두 Pod 2 × GPU 8
- **절차**: S10a에 이어서 실행. low 2개 제출 → 130초(둘 다 120초 이상) → high 2개 동시 제출 → 60초 snapshot과 PreemptionLimit status → 270초 더(330초) snapshot
- **판정**: 첫 300초 동안 선점 1회, window가 지난 뒤 두 번째 선점이면 ✅
- **결과**: 기대대로. [로그](../results/phase1/s10b-preemption-limit.md) · [test-results](test-results.md#phase-1-kueue-v0212)

<a id="s11"></a>
### S11. 마감 시각 기반 우선순위 controller (Kueue)

- **목적**: Job annotation의 마감 시각을 보고 우선순위를 올리는 외부 controller를 Kueue에서 쓸 수 있는지 봅니다.
- **부하**: 모두 Pod 2 × GPU 8, normal
  - b-1, c-1, a-1, a-2: 쿼터를 채움
  - a-urgent: annotation `example.com/deadline` = 지금 + 5분
  - a-later: 지금 + 5일
- **절차**: `./scripts/phase1-kueue.sh s11`. a-urgent, a-later 제출·annotation → 20초 → `BACKEND=kueue HIGH_WITHIN=600 NORMAL_WITHIN=3600 ONCE=1 ./scripts/deadline-priority-controller.sh`(한 번만 reconcile) → 60초 → snapshot
- **판정**: a-urgent만 high로 바뀌어 a-1 또는 a-2를 선점하고, a-later는 normal로 Pending이면 ✅
- **결과**: 기대대로. [로그](../results/phase1/s11-deadline-controller.md) · [controller](../scripts/deadline-priority-controller.sh) · [test-results](test-results.md#phase-1-kueue-v0212)

---

## Phase 2-1. Volcano v1.16.1

공통: 가짜 GPU 노드 8대, 위 [큐 구성](#queue-config)의 Volcano 열. 설치 `./scripts/phase2-volcano.sh install`([manifests/volcano/values.yaml](../manifests/volcano/values.yaml)), 실행 `./scripts/phase2-volcano.sh <id>`. Job마다 PodGroup(`minMember` = Pod 수)과 batch/v1 Job을 만듭니다. 측정은 Queue `allocated`, PodGroup phase, Job별 Pod phase, Job `failed` 수를 찍은 snapshot입니다.

`backoffLimit`: 스크립트 기본값은 0입니다. V2·V3·V4는 `backoffLimit: 6`으로 다시 실행했습니다(결과 디렉터리 [results/phase2-volcano-backoff6/](../results/phase2-volcano-backoff6/), 스크립트의 `OUT_SUFFIX` 기능). 다시 실행할 때 쓴 정확한 명령은 (파일에서 확인 못 함).

<a id="v0"></a>
### V0. S0 deadlock 조건을 Volcano gang으로

- **목적**: Pod 단위 gang이 S0의 deadlock을 막는지 봅니다(Kueue S5a에 대응).
- **부하**: vc-a(Queue team-a)에 job-a, job-b. 각 Pod 10 × GPU 4 = 40장, vc-normal, `DURATION=600`
- **절차**: `./scripts/phase2-volcano.sh v0`. 시행마다 정리 → 동시 제출 → 45초 → snapshot. 3회
- **판정**: 한 Job은 Pod 10개 Running, 다른 Job은 0개이면 ✅
- **결과**: 3회 모두 기대대로. [로그](../results/phase2-volcano/v0-gang-deadlock.md) · [test-results](test-results.md#phase-2-1-volcano-v1161)

<a id="v2"></a>
### V2. 같은 Queue 안 우선순위 선점

- **목적**: `preempt` action이 같은 Queue에서 낮은 우선순위를 선점하는지 봅니다(S2에 대응).
- **부하**: b-1, c-1(vc-normal), a-low-1, a-low-2(vc-low), a-high-1(vc-high). 모두 Pod 2 × GPU 8
- **절차**: `./scripts/phase2-volcano.sh v2`. 4개 제출 → 45초 → snapshot → a-high-1 → 60초, 180초 뒤 snapshot, Evict 이벤트
- **판정**: low가 필요한 만큼만 evict되고 high 실행, team-a 32장 유지이면 ✅
- **결과**: `backoffLimit: 0`에서는 low 2개가 Failed(⚠️), `backoffLimit: 6`에서는 기대대로(✅). [1차](../results/phase2-volcano/v2-priority-preemption.md) · [재실행](../results/phase2-volcano-backoff6/v2-priority-preemption.md) · [test-results](test-results.md#phase-2-1-volcano-v1161)

<a id="v3"></a>
### V3. Queue 간 빌려 쓰기와 회수

- **목적**: `capacity` plugin과 `reclaim` action으로 빌려 준 GPU를 회수하는지 봅니다(S3에 대응).
- **부하**: a-1~a-4(vc-a, Pod 2 × GPU 8, vc-normal, 64장), b-1(vc-b, 같은 크기)
- **절차**: `./scripts/phase2-volcano.sh v3`. a-1~a-4를 2초 간격 → 45초 → snapshot → b-1 → 60초, 180초 뒤 snapshot
- **판정**: B 몫 16장이 A에게서 회수되어 b-1 실행이면 ✅
- **결과**: `backoffLimit: 6`에서 A 64 → 48. [로그](../results/phase2-volcano-backoff6/v3-borrow-reclaim.md) · [1차](../results/phase2-volcano/v3-borrow-reclaim.md) · [test-results](test-results.md#phase-2-1-volcano-v1161)

<a id="v4"></a>
### V4. 공정 분배

- **목적**: 비어 있는 팀 C의 16장을 A, B가 어떻게 나누는지 봅니다(S4에 대응).
- **부하**: S4와 같음. a-1~a-12, b-1~b-12(Pod 1 × GPU 8, `DURATION=90`, vc-normal)
- **절차**: `./scripts/phase2-volcano.sh v4`. A 12개 → 30초 → B 12개 → 30초, 120초, 240초 뒤 snapshot
- **판정**: 빌린 16장이 8 / 8로 나뉘고 전환 중 GPU가 놀지 않으면 ✅
- **결과**: A 32 / B 32(C의 16장 전부 B), 전환 중 GPU가 놂(⚠️). [로그](../results/phase2-volcano-backoff6/v4-fair-sharing.md) · [1차](../results/phase2-volcano/v4-fair-sharing.md) · [test-results](test-results.md#phase-2-1-volcano-v1161)

<a id="v5"></a>
### V5. 실제 노드 부족

- **목적**: 노드가 모자라면 Pod를 하나도 bind하지 않는지 봅니다(S5b/S5c에 대응).
- **환경**: 노드 1대 cordon(실제 GPU 56장)
- **부하**: vc-a big-1(Pod 8 × GPU 8 = 64장, vc-normal, `DURATION=600`)
- **절차**: `./scripts/phase2-volcano.sh v5`. cordon → 제출 → 60초 → snapshot, PodGroup 이벤트 → uncordon → 30초 → snapshot
- **판정**: cordon 중 Pending 8개(Running 0), uncordon 뒤 8개 Running이면 ✅
- **결과**: 기대대로. [로그](../results/phase2-volcano/v5-gang-node-shortage.md) · [test-results](test-results.md#phase-2-1-volcano-v1161)

---

## Phase 2-2. KAI Scheduler v0.22.0

공통: 가짜 GPU 노드 8대, 위 [큐 구성](#queue-config)의 KAI 열. 설치 `./scripts/phase2-kai.sh install`([manifests/kai/](../manifests/kai/)), 실행 `./scripts/phase2-kai.sh <id>`. 측정은 Queue `allocated`, PodGroup(scheduling condition), Job별 Pod phase, Job `failed` 수입니다.

`backoffLimit`: [test-results.md](test-results.md#phase-2-2-kai-scheduler-v0220)는 K0~K5를 `backoffLimit: 6`으로 돌렸다고 적고 있고, K2 로그에서 Pod가 실패로 집계된 뒤에도 Job이 계속 실행된 것이 이와 맞습니다. 스크립트 기본값은 0이므로 `BACKOFF_LIMIT=6` 환경 변수로 실행한 것으로 보이지만, 명령 자체는 (파일에서 확인 못 함).

> [!NOTE]
> **KAI의 preemptible 구분**: PriorityClass 값이 100 이상이면 non-preemptible입니다. non-preemptible 작업은 선점당하지 않지만 자기 Queue `quota`를 넘어 빌려 쓰지 못합니다. 그래서 이 테스트는 low·normal에 `train`(50), high에 `build-preemptible`(75)을 썼습니다.

<a id="k0"></a>
### K0. S0 deadlock 조건을 KAI gang으로

- **목적**: V0과 같습니다.
- **부하**: kai-a(Queue team-a)에 job-a, job-b. 각 Pod 10 × GPU 4, `train`, `DURATION=600`
- **절차**: `./scripts/phase2-kai.sh k0`. 동시 제출 → 45초 → snapshot. 3회
- **판정**: 한 Job만 Pod 10개 Running, 다른 Job 0개이면 ✅
- **결과**: 3회 모두 기대대로(`OverLimit`). [로그](../results/phase2-kai/k0-gang-deadlock.md) · [test-results](test-results.md#phase-2-2-kai-scheduler-v0220)

<a id="k2"></a>
### K2. 같은 Queue 안 우선순위 선점

- **부하**: b-1, c-1, a-low-1, a-low-2(`train`), a-high-1(`build-preemptible`). 모두 Pod 2 × GPU 8
- **절차**: `./scripts/phase2-kai.sh k2`. V2와 같은 순서(45초 → high → 60초, 180초)
- **판정**: V2와 같습니다.
- **결과**: low Job 하나의 Pod 2개를 함께 evict. [로그](../results/phase2-kai/k2-priority-preemption.md) · [test-results](test-results.md#phase-2-2-kai-scheduler-v0220)

<a id="k3"></a>
### K3. Queue 간 빌려 쓰기와 회수

- **부하**: a-1~a-4, b-1(Pod 2 × GPU 8, `train`)
- **절차**: `./scripts/phase2-kai.sh k3`. V3와 같은 순서
- **결과**: A의 가장 최근 Job 하나를 통째로 회수(64 → 48). [로그](../results/phase2-kai/k3-borrow-reclaim.md) · [test-results](test-results.md#phase-2-2-kai-scheduler-v0220)

<a id="k4"></a>
### K4. 공정 분배

- **부하**: a-1~a-12, b-1~b-12(Pod 1 × GPU 8, `DURATION=90`, `train`)
- **절차**: `./scripts/phase2-kai.sh k4`. V4와 같은 순서
- **결과**: C의 16장을 A 8 / B 8로 나눔, 전환 중에도 64장 사용. [로그](../results/phase2-kai/k4-fair-sharing.md) · [test-results](test-results.md#phase-2-2-kai-scheduler-v0220)

<a id="k5"></a>
### K5. 실제 노드 부족

- **부하**: 노드 1대 cordon 후 kai-a big-1(Pod 8 × GPU 8, `train`, `DURATION=600`)
- **절차**: `./scripts/phase2-kai.sh k5`. V5와 같은 순서
- **결과**: "Resources were found for 7 pods while 8 are required"로 bind하지 않음, uncordon 30초 뒤 8개 Running. [로그](../results/phase2-kai/k5-gang-node-shortage.md) · [test-results](test-results.md#phase-2-2-kai-scheduler-v0220)

---

## 실행 중 우선순위 올리기 (K9, V9, K11, V11)

S9, S11과 같은 질문을 Volcano와 KAI에서 봅니다. 공통 부하: 팀 B, C가 b-1, c-1로 자기 몫을 채우고, 팀 A가 a-1, a-2(Pod 2 × GPU 8, 낮은 우선순위)로 32장을 채운 뒤 Pending Job을 더 제출합니다.

<a id="k9"></a>
### K9. KAI: PodGroup priorityClassName 변경

- **목적**: 사용자가 바꿀 수 있는 필드로 실행 중 우선순위를 올릴 수 있는지 봅니다.
- **부하**: b-1, c-1, a-1, a-2, a-3(모두 `train`, Pod 2 × GPU 8). a-3은 40초 뒤 제출, Pending. `backoffLimit`은 스크립트 기본값(0)
- **절차**: `./scripts/phase2-kai.sh k9`
  1. a-3의 PodGroup `pg-a-3-*`의 `spec.priorityClassName`을 `build-preemptible`로 patch → 15초 뒤 값 확인 → 60초 → snapshot
  2. Job a-3에 label `priorityClassName=build-preemptible` → 15초 뒤 PodGroup 값 확인 → 60초 → snapshot, 선점 이벤트
- **판정**: 변경이 유지되고 a-3이 선점해 실행되면 ✅
- **결과**: PodGroup 값을 pod-grouper가 15초 안에 되돌림, 그 사이 선점이 일어남(⚠️). [로그](../results/phase2-kai/k9-priority-raise.md) · [실행 로그](../results/run-k9.log) · [test-results](test-results.md#실행-중-우선순위-올리기-k9-v9-k11-v11)

<a id="v9"></a>
### V9. Volcano: PodGroup priorityClassName 변경

- **부하**: b-1, c-1(vc-normal), a-1, a-2, a-3(vc-low). 모두 Pod 2 × GPU 8, `backoffLimit: 6`. a-3은 40초 뒤 제출
- **절차**: `./scripts/phase2-volcano.sh v9`. 30초 → snapshot → PodGroup a-3을 vc-high로 patch → 15초 뒤 값 확인 → 60초(75초) snapshot → 60초(135초) snapshot, Evict 이벤트
- **판정**: 변경이 유지되고 a-3이 gang 단위로 선점해 실행되면 ✅
- **결과**: 변경 유지, a-3 Running. 그러나 a-1, a-2에서 Pod가 하나씩만 evict되어 두 gang이 반쯤 남음(⚠️). [로그](../results/phase2-volcano/v9-priority-raise.md) · [test-results](test-results.md#실행-중-우선순위-올리기-k9-v9-k11-v11)

<a id="k11"></a>
### K11. KAI: 마감 시각 기반 controller

- **목적**: K9의 대안으로, controller가 **아직 bind된 Pod가 없는 Job만** 더 높은 PriorityClass로 다시 만드는(delete → create) 방식이 동작하는지 봅니다.
- **부하**: b-1, c-1, a-1, a-2, a-urgent, a-later(모두 `train`, Pod 2 × GPU 8, `backoffLimit`은 스크립트 기본값 0)
  - a-urgent: deadline 지금 + 5분, a-later: + 5일, 실행 중인 a-1: + 5분
- **절차**: `./scripts/phase2-kai.sh k11`. 30초 → snapshot → `BACKEND=kai HIGH_WITHIN=600 NORMAL_WITHIN=3600 ONCE=1 ./scripts/deadline-priority-controller.sh`(HIGH = `build`(100)) → 75초 → snapshot, Job별 PriorityClass, 선점 이벤트
- **판정**: a-urgent만 `build`로 다시 만들어져 실행, a-later Pending, a-1은 건드리지 않으면 ✅
- **결과**: 기대대로. 선점된 a-2는 `backoffLimit: 0`이라 Failed. [로그](../results/phase2-kai/k11-deadline-controller.md) · [test-results](test-results.md#실행-중-우선순위-올리기-k9-v9-k11-v11)

<a id="v11"></a>
### V11. Volcano: 마감 시각 기반 controller

- **부하**: b-1, c-1(vc-normal), a-1, a-2, a-urgent, a-later(vc-low). 모두 Pod 2 × GPU 8, `backoffLimit: 6`. a-urgent deadline + 5분, a-later + 5일
- **절차**: `./scripts/phase2-volcano.sh v11`. 30초 → snapshot → `BACKEND=volcano HIGH_WITHIN=600 NORMAL_WITHIN=3600 ONCE=1 ./scripts/deadline-priority-controller.sh`(PodGroup `priorityClassName`을 vc-high로 patch) → 75초 → snapshot, Evict 이벤트
- **판정**: a-urgent만 vc-high로 실행, a-later Pending이면 ✅. 선점이 gang 단위가 아니면 ⚠️
- **결과**: 우선순위 올리기는 됨, a-1·a-2에서 Pod가 하나씩만 evict(⚠️). [로그](../results/phase2-volcano/v11-deadline-controller.md) · [test-results](test-results.md#실행-중-우선순위-올리기-k9-v9-k11-v11)

---

## Phase 2-3. Kueue + Volcano

공통: Kueue는 Phase 1과 같은 ClusterQueue, Volcano는 [manifests/kueue-volcano/](../manifests/kueue-volcano/) 설정(action `enqueue, allocate, backfill`만, plugin `priority, gang, conformance, predicates, nodeorder, binpack`, 제한 없는 Queue `kueue-admitted` 하나). Job마다 Volcano PodGroup(`queue: kueue-admitted`)과 Kueue label이 있는 batch/v1 Job(`schedulerName: volcano`, `backoffLimit: 6`)을 만듭니다. 설치 `./scripts/phase2-kueue-volcano.sh install`, 실행 `./scripts/phase2-kueue-volcano.sh <id>`. 측정은 Workload 상태, PodGroup phase, Pod phase(scheduling gate 수 포함)입니다.

<a id="kv1"></a>
### KV1. 노드 부족 + TAS 없는 flavor

- **목적**: S5c 상황에서 Volcano가 일부 Pod만 bind하는 것을 막는지 봅니다.
- **환경**: [manifests/kueue/03-notas.yaml](../manifests/kueue/03-notas.yaml)(cq-notas, team-x), 노드 1대 cordon
- **부하**: team-x big-1(Pod 8 × GPU 8, normal, `DURATION=600`)
- **절차**: cordon → 제출 → 60초, 160초 뒤 snapshot, Workload 이벤트 → uncordon
- **판정**: Kueue Admitted라도 Volcano가 Pod를 하나도 bind하지 않으면 GPU 낭비 없음(✅). 쿼터가 timeout까지 묶이면 ⚠️
- **결과**: Pending 8, 쿼터는 timeout까지 묶임. [로그](../results/phase2-kueue-volcano/kv1-node-shortage-no-tas.md) · [test-results](test-results.md#phase-2-3-kueue--volcano-조합)

<a id="kv2"></a>
### KV2. Kueue 밖 GPU Pod와의 경합

- **목적**: S7 상황에서 gang이 깨지지 않는지 봅니다.
- **부하**: team-a big-1(Pod 8 × GPU 8, TAS flavor) + team-b 일반 Pod rogue-1(GPU 8)
- **절차**: 시행마다 제출 직후 rogue-1 생성 → 40초 → Running/Pending 수. 3회
- **판정**: 일부만 Running이면 gang 깨짐(❌). 0개 Running이고 일반 Pod만 Running이면 gang 유지(✅)
- **결과**: 3회 모두 Pod 0개 bind, 8개 Pending. [로그](../results/phase2-kueue-volcano/kv2-race-non-kueue-pod.md) · [test-results](test-results.md#phase-2-3-kueue--volcano-조합)

<a id="kv3"></a>
### KV3. Kueue 선점 + Volcano bind

- **부하**: b-1, c-1(normal), a-low-1, a-low-2(low), a-high-1(high). 모두 Pod 2 × GPU 8
- **절차**: 4개 제출 → 45초 → snapshot → a-high-1 → 60초 → snapshot
- **판정**: Kueue가 low 하나를 suspend하고 Volcano는 선점하지 않으면 ✅
- **결과**: 기대대로. [로그](../results/phase2-kueue-volcano/kv3-kueue-preemption.md) · [test-results](test-results.md#phase-2-3-kueue--volcano-조합)

<a id="kv4"></a>
### KV4. Kueue TAS + Volcano bind

- **부하**: tas-rack(team-a, Pod 2 × GPU 8, required=rack), tas-block(team-b, Pod 4 × GPU 8, required=block). 둘 다 normal, `DURATION=600`
- **절차**: 두 Job 제출 → 60초 → snapshot, Pod별 노드·`schedulerName`·`nodeSelector`, 노드 block/rack
- **판정**: Volcano가 Kueue TAS가 넣은 `nodeSelector`를 지켜 rack 하나, block 하나에 배치하면 ✅
- **결과**: 기대대로. [로그](../results/phase2-kueue-volcano/kv4-tas-with-volcano.md) · [test-results](test-results.md#phase-2-3-kueue--volcano-조합)

---

## 스케줄러별 비교

<a id="n1"></a>
### N1. 실행 중 노드 장애 (Volcano, KAI)

- **목적**: S8과 같은 장애에서 Volcano와 KAI가 gang 단위로 정리하는지 봅니다.
- **부하**: big-1(Pod 8 × GPU 8, `DURATION=900`, `backoffLimit: 6`). Volcano: vc-a, PodGroup `minMember` 8, vc-normal. KAI: kai-a, `batch-min-member` 8, `train`
- **절차**: `./scripts/phase2-volcano.sh n1`, `./scripts/phase2-kai.sh n1`. S8과 같음: 40초 → drain → 30초, 90초 snapshot과 이벤트 → uncordon → 60초 snapshot
- **판정**: 남은 Pod 7개가 GPU를 붙잡고 있는지, 노드 복구 후 Job이 다시 실행되는지
- **결과**: Volcano는 남은 7개가 계속 Running(⚠️), KAI는 모두 evict했지만 Job이 `BackoffLimitExceeded`로 Failed(⚠️). Kueue 비교값은 [S8](#s8). [Volcano 로그](../results/phase2-volcano/n1-node-failure.md) · [KAI 로그](../results/phase2-kai/n1-node-failure.md) · [test-results](test-results.md#노드-장애-n1-스케줄러별-비교)

<a id="f1"></a>
### F1. GPU fragmentation

- **목적**: 작은 GPU 요청이 노드에 흩어져서 큰 요청이 들어갈 자리가 없어지는지(fragmentation) 봅니다.
- **환경**: 가짜 GPU 노드 8대. 구성 5가지
  - `kueue-tas`: team-a, cq-team-a(TAS flavor, B·C 쿼터를 빌려 64까지)
  - `kueue-notas`: team-x, cq-notas(TAS 없음, 배치는 kube-scheduler 기본 점수)
  - `volcano`: vc-a, Queue team-a, [manifests/volcano/values.yaml](../manifests/volcano/values.yaml)(`binpack` 기본 인자)
  - `volcano` + [values-binpack-gpu.yaml](../manifests/volcano/values-binpack-gpu.yaml)(`binpack.resources: nvidia.com/gpu`, `nodeorder` `leastrequested.weight: 0`). 결과 파일 이름으로 보아 `TAG=binpack-gpu`로 실행했습니다. Helm 재설치 명령은 (파일에서 확인 못 함)
  - `kai`: kai-a, Queue team-a, `train`, 기본 설정
- **부하**: 단일 Pod batch/v1 Job 24개, GPU 1, 2, 4, 1을 6번 반복(합계 48장), `DURATION=900`, Kueue는 normal. 그 뒤 GPU 8장짜리 단일 Pod Job 2개(f1-big-1, f1-big-2)
- **절차**: `./scripts/f1-fragmentation.sh <kueue-tas|kueue-notas|volcano|kai>`. 작은 Job을 2초 간격으로 제출 → 60초 → 노드별 사용·빈 GPU → 큰 Job 2개 제출 → 60초 → Running 수
- **판정**: 빈 GPU 16장이 노드 2대에 모여 있고(GPU 8장이 모두 빈 노드 2대) 큰 Job 2/2 Running이면 ✅, 0/2면 ❌
- **결과**: Kueue TAS, KAI, Volcano(GPU binpack)는 ✅, Kueue TAS 없음과 Volcano 기본 binpack은 ❌. [results/f1-fragmentation/](../results/f1-fragmentation/) · [test-results](test-results.md#fragmentation-f1-스케줄러별-비교)

---

## Phase 3. 실제 GPU

공통: node group `gpu-l4`(g6.xlarge, NVIDIA L4 × 1) 2대, label `gpu-type=l4`, taint `nvidia.com/gpu:NoSchedule`([infra/cluster.yaml](../infra/cluster.yaml)). [GPU Operator](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/index.html) v26.7.3([values](../manifests/gpu/gpu-operator-values.yaml)), [device plugin](https://github.com/NVIDIA/k8s-device-plugin) v0.20.2.

<a id="g1"></a>
### G1. GPU Operator + nvidia-smi

- **목적**: GPU Operator와 device plugin으로 실제 GPU가 노드 resource로 보이고 Pod에 할당되는지 봅니다.
- **부하**: Pod 1개([manifests/gpu/nvidia-smi-pod.yaml](../manifests/gpu/nvidia-smi-pod.yaml)): CUDA(Compute Unified Device Architecture) base 이미지, `nvidia.com/gpu: 1`, `nvidia-smi -L`
- **절차**: 실행 명령은 (파일에서 확인 못 함). 결과 파일에는 노드별 `nvidia.com/gpu`, product, memory, driver와 Pod의 `nvidia-smi -L` 출력이 있습니다.
- **판정**: 노드 2대 모두 `nvidia.com/gpu: 1`, Pod에서 GPU가 보이면 ✅
- **결과**: 기대대로. [로그](../results/phase3/g1-nvidia-smi.md) · [test-results](test-results.md#phase-3-실제-gpu-g6xlarge-nvidia-l4--1-2대)

<a id="g2"></a>
### G2. Kueue `l4` flavor, 2노드 GPU gang

- **목적**: 실제 GPU에서 Kueue 쿼터와 여러 노드에 걸친 gang Job이 동작하는지 봅니다.
- **환경**: [manifests/gpu/kueue-l4.yaml](../manifests/gpu/kueue-l4.yaml): flavor `l4`(Topology `zone → hostname`), ClusterQueue `cq-gpu-l4` GPU 쿼터 2, namespace team-gpu
- **부하**: [scripts/gen-gpu-job.sh](../scripts/gen-gpu-job.sh)로 만든 batch/v1 Indexed Job 2개(g2-a, g2-b). 각 Pod 2개 × `nvidia.com/gpu: 1`, `podset-required-topology: topology.kubernetes.io/zone`, rendezvous 후 `nvidia-smi` → `sleep 60`
- **절차**: `NAME=g2-a ./scripts/gen-gpu-job.sh | kubectl create -f -`, g2-b도 같음(결과 파일 기준 1초 간격). 50초, 110초 뒤 Workload와 Pod 배치 기록. 정확한 실행 명령은 (파일에서 확인 못 함)
- **판정**: 첫 Job이 노드 2대에 하나씩 서로 다른 GPU로 실행되고, 두 번째 Job은 쿼터 대기 후 실행되면 ✅
- **결과**: 기대대로. [로그](../results/phase3/g2-kueue-l4-gang.md) · [test-results](test-results.md#phase-3-실제-gpu-g6xlarge-nvidia-l4--1-2대)

<a id="g3"></a><a id="g3a"></a><a id="g3b"></a>
### G3a, G3b. GPU 공유 (time-slicing, KAI fractional GPU)

- **목적**: GPU 1장을 여러 Pod가 나눠 쓰는 두 방법을 봅니다.
- **절차**: `./scripts/phase3-g3-sharing.sh`(노드 A에서 G3a, 노드 B에서 G3b를 이어서 실행)
- **G3a** [time-slicing](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/gpu-sharing.html)
  - 환경: [manifests/gpu/time-slicing.yaml](../manifests/gpu/time-slicing.yaml)(replicas 4)을 ClusterPolicy에 연결하고 노드 A에 label `nvidia.com/device-plugin.config=l4-ts4`. allocatable이 4가 될 때까지 대기
  - 부하: namespace ts-test에 Pod 4개(`nvidia.com/gpu: 1` limit, `nodeSelector`로 노드 A, `nvidia-smi` 후 sleep 120)
  - 판정: Pod 4개가 같은 GPU UUID(Universally Unique Identifier)로 실행되면 ✅
- **G3b** KAI [fractional GPU](https://github.com/kai-scheduler/KAI-Scheduler/tree/main/docs/gpu-sharing)
  - 부하: kai-a에 Pod 2개(annotation `gpu-fraction: "0.5"`, `nvidia.com/gpu` 요청 없음, `schedulerName: kai-scheduler`, `train`, 노드 B)
  - 판정: 두 Pod가 같은 L4에서 실행되면 ✅. reservation Pod도 기록
- **결과**: 둘 다 기대대로, 메모리 격리 없음. [로그](../results/phase3/g3-gpu-sharing.md) · [test-results](test-results.md#phase-3-실제-gpu-g6xlarge-nvidia-l4--1-2대)

<a id="g4"></a>
### G4. MIG 분할과 Kueue MIG 쿼터 (보류)

- **목적**: [MIG(Multi-Instance GPU)](https://docs.nvidia.com/datacenter/tesla/mig-user-guide/)로 나눈 resource를 Kueue 쿼터로 관리할 수 있는지 봅니다.
- **환경**: 계획은 p4d.24xlarge(A100 × 8). 실제로는 On-Demand 용량을 얻지 못해 p5 Spot 1대(H100 × 8)를 확보했습니다.
- **부하(스크립트)**: 노드 label `nvidia.com/mig.config=all-balanced` → 노드가 보고한 `nvidia.com/mig-*` resource로 ClusterQueue `cq-mig` 생성(가장 작은 프로파일 쿼터는 실제 개수의 절반) → 작은 프로파일 Job(Pod 4개씩, 쿼터보다 1개 많게)과 가장 큰 프로파일 Job(Pod 2개)
- **절차**: `GPU_TYPE=h100 PROFILE=all-balanced ./scripts/phase3-g4-mig.sh`(사용법 기준. 실제로 쓴 `GPU_TYPE` 값은 (파일에서 확인 못 함)). 90초 뒤 Workload, 쿼터 사용량, Pod 안 MIG 장치
- **결과**: 첫 실행이 MIG resource가 생기기 전에 끝났고(스크립트 수정 완료), 이후 보류. 결과 파일 없음. [스크립트](../scripts/phase3-g4-mig.sh) · [test-results](test-results.md#phase-3-실제-gpu-g6xlarge-nvidia-l4--1-2대)

---

<a id="i1"></a>

## 컨테이너 이미지 다운로드 (I1)

공통: [scripts/i1-image-pull.sh](../scripts/i1-image-pull.sh). 스케줄러 영향을 빼려고 Pod를 `nodeName`으로 노드에 바로 놓습니다. Pod는 이미지 하나로 `sleep 1800`, `imagePullPolicy: IfNotPresent`, CPU 100m 요청입니다. 노드 하나당 Pod 1개입니다.

- **측정**: Pod별 "Pod 생성(`creationTimestamp`) → 컨테이너 시작(`startedAt`)", kubelet `Pulled` 이벤트의 pull 시간, **gang 시작 시간** = 첫 Pod 생성 → 마지막 컨테이너 시작. 최소·p50·p90(50번째·90번째 백분위수)·최대
- **이미지**: AWS(Amazon Web Services) Deep Learning Containers `pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`(압축 10.2GB). I1a만 `pytorch-inference:2.6.0-gpu-py312-cu124-ubuntu22.04-ec2`(8.5GB)
- 해석은 [image-pull.md](image-pull.md#측정-결과-i1)에 있습니다.

<a id="i1a"></a>
### I1a. 노드 1대만 받기

- **목적**: 경합이 없을 때 노드 하나가 이미지를 받는 시간을 봅니다.
- **환경**: 기존 `fake-gpu` 노드(m5.xlarge, gp3 80GB 3000 IOPS(Input/Output Operations Per Second) / 125 MiB/s, EKS AL2023(Amazon Linux 2023) 기본 containerd) 중 AZ(Availability Zone)마다 1대(3대). 경로는 public ECR(Elastic Container Registry) → NAT(Network Address Translation) gateway 1개
- **부하**: 한 번에 노드 1대씩, Pod 1개
- **절차**: `./scripts/i1-image-pull.sh cold`의 마지막 단계(I1b, I1c 뒤, I1b와 다른 이미지로)
- **결과**: 219~221초, 기존 노드 1대만 296초. [로그](../results/i1-image-pull/i1-image-pull-cold.md) · [test-results](test-results.md#컨테이너-이미지-다운로드-i1)

<a id="i1b"></a>
### I1b. 노드 8~128대 동시 (public ECR + NAT gateway)

- **목적**: gang 시작처럼 많은 노드가 같은 이미지를 동시에 받을 때 느려지는지 봅니다.
- **환경**: node group `pull-test`([infra/nodegroup-pull-test.yaml](../infra/nodegroup-pull-test.yaml)): m5.xlarge / m6i.xlarge / m7i.xlarge 혼합, gp3 80GB, AZ 2a/2b/2d. 경로 public ECR → NAT gateway 1개(AZ 2a)
- **부하**: 단계마다 Ready 노드 수만큼 Pod(노드당 1개)를 한 번의 `kubectl apply`로 생성
- **절차**: `ROLE=pull-test WAIT_LOOPS=360 STEPS="..." ./scripts/i1-image-pull.sh scale`. 단계마다 node group을 N대로 늘림 → Ready 대기 → 측정 → 0대로 줄임. 결과 파일의 단계 순서는 16, 32, 64, 128, 8대입니다. 실제 `STEPS` 값은 (파일에서 확인 못 함)
- **판정**: 노드 수가 늘어도 gang 시작 시간이 8대와 비슷하면 ✅, 늘어지면 ⚠️
- **결과**: 32대부터 늘어짐(128대 789초). [로그](../results/i1-image-pull/i1-image-pull-scale.md) · [test-results](test-results.md#컨테이너-이미지-다운로드-i1)

<a id="i1b-vpce"></a>
### I1b-vpce. 노드 8~128대 동시 (private ECR + VPC endpoint)

- **목적**: I1b의 지연이 NAT gateway 경로 때문인지 봅니다.
- **환경**: I1b와 같은 node group. 같은 이미지를 private ECR에 복사하고 [infra/vpc-endpoints-ecr.sh](../infra/vpc-endpoints-ecr.sh)로 `ecr.api`·`ecr.dkr` interface endpoint + S3 gateway endpoint를 만듦(VPC(Virtual Private Cloud) endpoint, NAT gateway를 거치지 않음)
- **절차**: I1b와 같은 `scale`, `IMAGE_B`(private ECR 이미지), `VIA`(경로 설명), `SCALE_OUT=results/i1-image-pull/i1-image-pull-scale-vpce.md`를 바꿔 실행. 단계 순서 16, 32, 64, 128, 8대
- **결과**: 노드 수와 관계없이 gang 시작 277~282초. [로그](../results/i1-image-pull/i1-image-pull-scale-vpce.md) · [test-results](test-results.md#컨테이너-이미지-다운로드-i1)

<a id="i1c"></a>
### I1c. 이미 받아 둔 노드에서 다시 시작

- **목적**: 미리 받아 두면(pre-pull) 얼마나 빨라지는지 봅니다.
- **환경 / 부하**: `fake-gpu` 노드 8대에서 `cold`의 첫 단계(8대 동시 pull)를 끝낸 직후, 같은 노드 8대에 같은 이미지로 Pod 8개를 다시 만듦
- **절차**: `./scripts/i1-image-pull.sh cold`의 두 번째 단계
- **결과**: 1초 이내. [로그](../results/i1-image-pull/i1-image-pull-cold.md) · [test-results](test-results.md#컨테이너-이미지-다운로드-i1)

> [!NOTE]
> [results/i1-image-pull/i1-image-pull-run1.md](../results/i1-image-pull/i1-image-pull-run1.md)는 다른 이미지(2.10.0)로 잰 첫 측정입니다. [run2-invalid](../results/i1-image-pull/i1-image-pull-run2-invalid.md)는 `ctr images rm` 뒤에도 content가 남아 무효로 처리한 측정입니다. test-results 표에는 쓰지 않았습니다.

---

<a id="i2"></a>

## 이미지 pull 개선 방법별 측정 (I2)

<a id="i2-공통"></a>
공통
- **목적**: [image-pull.md](image-pull.md#방법별-측정-i2)의 해결 방법을 하나씩 켜고, 노드 하나의 "Pod 생성 → 컨테이너 시작" 시간이 얼마나 줄어드는지 봅니다.
- **환경**: 방법마다 node group 1대(P2P(Peer-to-Peer)는 2대), 모두 AZ 2a, 새 노드([infra/nodegroup-i2.yaml](../infra/nodegroup-i2.yaml)). 기본은 m6i.xlarge, gp3 80GB 기본값. 경로는 private ECR + VPC endpoint
- **부하**: 노드마다 Pod 1개(10.2GB `pytorch-training` 이미지). I2-8, 9만 이미지 2개
- **절차**: `ROLE=<role> IMAGE=<이미지> LABEL=<제목> ./scripts/i1-image-pull.sh measure`. 컨테이너 시작 뒤 `import torch` 시간은 `EXEC='python -c "import torch, torch.nn; print(torch.__version__)"'`로 잽니다. 방법별 설정과 명령은 [image-pull.md 명령어](image-pull.md#명령어)에 있습니다.
- **판정**: 기준(I2-2, 257초)보다 빨라지면 ✅, 그대로거나 느려지면 ⚠️

| ID | role(node group) | 방법과 부하 | 결과 | 로그 |
|---|---|---|---|---|
| <a id="i2-1"></a>I2-1 | i2-m5 | 기준: m5.xlarge, gp3 기본값 | 270s | [m5.md](../results/i2-pull-methods/m5.md) |
| <a id="i2-2"></a>I2-2 | i2-base | 기준: m6i.xlarge, gp3 기본값 | 257s | [base.md](../results/i2-pull-methods/base.md) |
| <a id="i2-3"></a>I2-3 | i2-gp3hi | gp3 `volumeThroughput: 1000`, `volumeIOPS: 16000` | 148s | [gp3hi.md](../results/i2-pull-methods/gp3hi.md) |
| <a id="i2-4"></a>I2-4 | i2-nvme | m6id.xlarge, instance store NVMe(Non-Volatile Memory Express) RAID(Redundant Array of Independent Disks) 0(nodeadm `localStorage.strategy: RAID0`) | 195s | [nvme.md](../results/i2-pull-methods/nvme.md) |
| <a id="i2-5"></a>I2-5 | i2-soci | SOCI(Seekable OCI) parallel pull(nodeadm `FastImagePull: true`) + gp3 기본값 | 277s | [soci.md](../results/i2-pull-methods/soci.md) |
| <a id="i2-6"></a>I2-6 | i2-soci-hi | SOCI parallel pull + gp3 1000 MiB/s, 16000 IOPS | 62s | [soci-hi.md](../results/i2-pull-methods/soci-hi.md) |
| <a id="i2-7"></a>I2-7 | i2-soci-nvme | SOCI parallel pull + m6id.xlarge NVMe RAID0 | 201s | [soci-nvme.md](../results/i2-pull-methods/soci-nvme.md) |
| <a id="i2-8"></a>I2-8 | i2-serial | kubelet `serializeImagePulls: true`. 이미지 2개(training 10.2GB + inference 8.5GB): ① Pod 1개에 컨테이너 2개(`IMAGE2`), ② Pod 2개에 하나씩(`IMAGE2` + `SPLIT=1`). ②는 새 노드에서 다시 잼 | ① 486s ② 260s, 488s | [serial.md](../results/i2-pull-methods/serial.md) |
| <a id="i2-9"></a>I2-9 | i2-parallel | I2-8과 같은 부하, `serializeImagePulls: false`(EKS AL2023 기본값) | ① 486s ② 421s, 550s | [parallel.md](../results/i2-pull-methods/parallel.md) |
| <a id="i2-10"></a>I2-10 | i2-ptc-miss, i2-ptc-hit | ECR pull through cache(prefix `ecr-public` → `public.ecr.aws`). miss: 첫 pull. hit: miss 측정 뒤 새 노드에서 같은 이미지 | 255s / 264s | [ptc-miss.md](../results/i2-pull-methods/ptc-miss.md) |
| <a id="i2-11"></a>I2-11 | i2-ds | [DaemonSet pre-pull](../manifests/i2/prepull-daemonset.yaml)을 먼저 배포하고 node group 생성. 노드가 이미지를 다 받은 뒤 학습 Pod 측정 | DaemonSet 270s, 학습 Pod 0~1s | [ds.md](../results/i2-pull-methods/ds.md) |
| <a id="i2-12"></a>I2-12 | i2-spegel-a, i2-spegel-b | [Spegel](../manifests/i2/spegel-values.yaml). 첫 노드 측정 뒤 둘째 노드 측정, Spegel metric으로 peer에서 받았는지 확인 | 260s / 254s | [spegel.md](../results/i2-pull-methods/spegel.md) |
| <a id="i2-13"></a>I2-13 | i2-df-a, i2-df-b | [Dragonfly](../manifests/i2/dragonfly-values.yaml). I2-12와 같은 순서, dfdaemon metric 확인 | 363s / 428s | [df.md](../results/i2-pull-methods/df.md) |
| <a id="i2-14"></a>I2-14 | i2-br | Bottlerocket(`amiFamily: Bottlerocket`), 이미지 캐시 없음 | 230s | [br.md](../results/i2-pull-methods/br.md) |
| <a id="i2-14b"></a>I2-14b | i2-br-snap(eksctl 밖에서 만든 node group) | Bottlerocket + 이미지를 받아 둔 data volume(`/dev/xvdb`)의 EBS(Elastic Block Store) snapshot으로 launch template 구성, `EXEC`로 `import torch` | 컨테이너 5s, `import torch` 75.3s | [br.md](../results/i2-pull-methods/br.md) |
| <a id="i2-14c"></a>I2-14c | i2-br-snap | I2-14b + [Fast Snapshot Restore](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-fast-snapshot-restore.html)(AZ 2a)를 켠 뒤 노드 생성 | 컨테이너 0s, `import torch` 6.2s | [br.md](../results/i2-pull-methods/br.md) |
| <a id="i2-15"></a>I2-15 | i2-soci-lazy | SOCI lazy loading: [i2-soci-convert.sh](../scripts/i2-soci-convert.sh)로 만든 SOCI index manifest v2 이미지(`2.5.1-soci`), parallel pull을 끈 soci snapshotter. 비교로 다 받은 노드(i2-ds)에서 같은 `EXEC` | 컨테이너 10s, `import torch` 17.1s(비교 2.1s) | [soci-lazy.md](../results/i2-pull-methods/soci-lazy.md) |
| <a id="i2-16"></a>I2-16 | i2-slim | slim image([images/pytorch-slim/Dockerfile](../images/pytorch-slim/Dockerfile), 압축 3.07GB) | 67s | [slim.md](../results/i2-pull-methods/slim.md) |
| <a id="i2-17"></a>I2-17 | i2-base | 이미지가 아니라 S3의 모델 weight 10 GiB(파일 8개)를 Pod에서 읽음: `aws s3 cp` → emptyDir / Mountpoint for Amazon S3 CSI(Container Storage Interface) driver / FSx for Lustre(첫·두 번째). [i2-weights.sh](../scripts/i2-weights.sh) `<s3cp\|mp\|fsx>`, [weights.yaml](../manifests/i2/weights.yaml) | 68s / 9s / 63s·18s | [weights.md](../results/i2-pull-methods/weights.md) |

> [!NOTE]
> I2-14c 절의 [br.md](../results/i2-pull-methods/br.md)에는 launch template에 `VolumeInitializationRate: 300`을 넣은 측정도 있습니다. EKS managed node group이 이 값을 빼서 I2-14b와 같은 조건이 되었으므로, test-results의 I2-14c는 Fast Snapshot Restore 측정입니다.

결과 요약: [test-results](test-results.md#이미지-pull-개선-방법별-측정-i2)

<a id="i3"></a>

## 이미지 pull 단계별 시간 (I3)

- **목적**: pull의 세 단계(다운로드, 압축 해제, 디스크 쓰기)를 따로 재서, [I2](#i2)의 "노드 하나에서는 디스크가 병목"을 단계별 숫자로 확인합니다.
- **환경**: EKS 노드가 아닌 EC2 인스턴스 m6i.xlarge 4대(AL2023, containerd 2.3.7, AZ 2c, internet gateway 경유). 디스크 gp3 80GB 기본값(125 MiB/s) 2대, gp3 1000 MiB/s / 16000 IOPS 2대. 이미지는 private ECR로 복사한 `pytorch-training`(압축 10.21GB, layer 43개)
- **부하**: 디스크 조건마다 한 대는 `full`(`ctr images pull` 한 번), 한 대는 `staged`(1. 네트워크만 → 2. `ctr content fetch` → 3. unpack → 4. `gzip -dc`만 → 5. `dd`만)
- **절차**: SSM Run Command로 4대에 동시에 `IMG=<이미지> ./scripts/i3-pull-stages.sh <full|staged>`. 스크립트: [i3-pull-stages.sh](../scripts/i3-pull-stages.sh)
- **판정**: 단계별 시간과 합이 `full`과 맞는지, 디스크 조건에 따라 어느 단계가 바뀌는지 봅니다(✅/❌ 판정 없음)
- **결과**: 125 MiB/s에서는 디스크 쓰기(압축 blob 77.6s, 압축 해제한 20GB 151.6s), 1000 MiB/s에서는 압축 해제(코어 1개 132s)가 병목. 네트워크만은 62s. [로그](../results/i3-pull-stages/stages.md), 해석: [image-pull.md](image-pull.md#단계별-시간-i3)

---

## Phase 4. KWOK 대규모

공통 환경
- [KWOK](https://kwok.sigs.k8s.io/) v0.8.0. 가짜 Node 192대(`./scripts/phase4-kwok.sh install`, `nodes`). 노드마다 `nvidia.com/gpu: 8`, CPU 96, memory 1Ti, taint `kwok.x-k8s.io/node=fake:NoSchedule`. 합계 GPU 1,536장
  - H100 flavor(`gpu-type=kwok-h100`) 128대: block `h-block-0~3`(4개) × rack 8개 × 노드 4대
  - A100 flavor(`gpu-type=kwok-a100`) 64대: block `a-block-0~1`(2개) × rack 8개 × 노드 4대
  - 즉 block 6개, rack 48개, rack 하나 = 노드 4대 = GPU 32장
- 노드 생성 로그에는 192대 중 Ready 190, Unknown 2로 찍혀 있습니다([로그](../results/run-._scripts_phase4-kwok.sh_nodes.log)).
- 팀 16개(`TEAMS=16`), namespace `kwok-team-00`~`15`
- Kueue 큐(`./scripts/phase4-kwok.sh queues`, [manifests/kwok/kueue-kwok.yaml](../manifests/kwok/kueue-kwok.yaml)): 팀마다 ClusterQueue `cq-kwok-NN`, Cohort `kwok-pool`, 쿼터 H100 64장 + A100 32장, 선점 설정은 Phase 1과 같음, Topology `block → rack → hostname`. Kueue `waitForPodsReady.blockAdmission`은 L1의 첫 측정만 `true`, 나머지는 `false`

> [!NOTE]
> **KWOK**: 실제 kubelet과 컨테이너 없이 Node와 Pod의 상태만 흉내 내는 도구입니다. Pod는 KWOK stage가 정한 시간이 지나면 Running, Succeeded로 바뀝니다. 여기서는 Pod annotation `pod-complete.stage.kwok.x-k8s.io/delay`로 실행 시간을 줍니다.

공통 부하(`gen_workloads`, `random.seed(42)`)
- Job마다 batch/v1 Job 1개(`gen-dist-job.sh`, Service 없음, `backoffLimit: 6`). **Job 2,000개는 서로 다른 batch/v1 Job 2,000개입니다.**
- 팀: 16개 중 무작위
- 크기: Pod 1 / 2 / 4 / 8개를 50 / 25 / 15 / 10% 확률로, Pod마다 GPU 8장. 기댓값은 Job당 Pod 2.4개(GPU 19.2장)
- flavor: H100 70%, A100 30%(Pod `nodeSelector` `gpu-type`)
- 실행 시간: 60~300초 무작위(KWOK delay)
- 우선순위: 테스트마다 비율을 줌(Kueue는 WorkloadPriorityClass label). L5의 KAI, Volcano는 모두 같은 PriorityClass

seed가 고정이라 Job 집합은 매번 같습니다. 같은 생성 코드를 로컬에서 다시 돌려 센 실제 수는 아래와 같습니다(L4의 Pod 수 분포가 결과 파일과 같아서 재현이 맞음을 확인했습니다).

| 집합 | Job | Pod 1 / 2 / 4 / 8개 Job | Pod 합계 | GPU 요청 합계 | 우선순위 |
|---|---|---|---|---|---|
| L1, L5 | 2,000 | 990 / 505 / 280 / 225 | 4,920 | 39,360 | low 598 / normal 1,200 / high 202 |
| L2 low | 400 | 198 / 87 / 67 / 48 | 1,024 | 8,192 | low 400 |
| L2 high | 150 | 71 / 35 / 23 / 21 | 401 | 3,208 | high 150 |
| L4 | 300 | 145 / 72 / 48 / 35 | 761 | 6,088 | normal 300 |

> [!WARNING]
> KWOK Pod는 delay annotation(60~300초)보다 **빨리 끝났습니다**([test-results 경고](test-results.md#phase-4-kwok-대규모-가짜-노드-192대-gpu-1536장)). 그래서 L1, L5는 GPU 용량보다 스케줄러가 Job을 받아 bind하는 **처리량**을 본 결과입니다.

<a id="l1"></a>
### L1. Workload 2,000개 일괄 제출 (Kueue)

- **목적**: Kueue가 Workload 2,000개를 얼마나 빨리 admission하는지, `blockAdmission` 설정의 영향을 봅니다.
- **부하**: 위 L1 집합(batch/v1 Job 2,000개, Pod 4,920개). 우선순위 low 30 / normal 60 / high 10%
- **절차**: `./scripts/phase4-kwok.sh l1`. 매니페스트 하나를 `kubectl create -f`로 한 번에 제출(약 24~49초 걸림) → 제출 시작 60초, 180초, 600초 뒤 측정. `blockAdmission: true`와 `false`로 각각 실행
- **측정**: Workload별 "Workload 생성 → `Admitted`"(끝난 Workload는 `QuotaReserved`) 시간의 p50/p90/p99, 제출 시작 60초 안에 admit된 수(초당), 현재 Preempted condition의 reason별 수, flavor별 GPU 쿼터 사용량
- **판정**: 600초 안에 대부분 admit되면 ✅, 처리가 사실상 멈추면 ❌
- **결과**: `blockAdmission: true` 600초에 54개(❌), `false` 600초에 1,969개(✅). [true](../results/phase4-kwok/l1-bulk-submit-blockadmission.md) · [false](../results/phase4-kwok/l1-bulk-submit.md) · [test-results](test-results.md#phase-4-kwok-대규모-가짜-노드-192대-gpu-1536장)

<a id="l2"></a>
### L2. 선점 폭주 (Kueue)

- **목적**: 클러스터가 low로 찬 상태에서 high가 대량으로 들어오면 선점이 얼마나 빨리 끝나는지 봅니다.
- **부하**: low Job 400개(Pod 1,024개, delay를 모두 3600초로 바꿔 오래 실행) + high Job 150개(Pod 401개, 이름 `h0NNNN`). 같은 seed라 high 150개의 팀·크기·flavor는 low의 앞 150개와 같습니다.
- **절차**: `./scripts/phase4-kwok.sh l2`. low 400개 제출 → 90초 → GPU 사용량 → high 150개 제출 → 30초, 90초, 180초 뒤 측정
- **측정**: high admitted 수, Preempted 이력이 있는 low 수, low admitted 수, flavor별 GPU 사용량
- **판정**: high 150개가 짧은 시간 안에 모두 admit되고 그 뒤 선점이 더 늘지 않으면(안정화) ✅
- **결과**: 30초에 high 137/150, low 124개 선점, 90초에 150/150. [로그](../results/phase4-kwok/l2-preemption-storm.md) · [test-results](test-results.md#phase-4-kwok-대규모-가짜-노드-192대-gpu-1536장)

<a id="l4"></a>
### L4. 대규모 TAS (Kueue, required=rack)

- **목적**: 대규모에서 TAS `required: rack`을 지키는지, 배치가 얼마나 걸리는지 봅니다.
- **부하**: L4 집합(Job 300개, 모두 normal, Pod annotation `podset-required-topology: kwok.example.com/rack`). Pod 8개(64장) Job 35개는 rack 하나(32장)에 안 들어가므로 Pending이 맞습니다.
- **절차**: `./scripts/phase4-kwok.sh l4`. 한 번에 제출 → 120초 → 측정. 2회 실행(1회차, 재현)
- **측정**: L1과 같은 admission 지연, Pod가 배치된 Job 수, **rack 2개 이상에 걸친 Job 수**(위반), Job별 Pod 수 분포, topology 때문에 Pending인 Workload 수. 위반 Job은 Pod별 노드·phase와 Workload `topologyAssignment`·condition·eviction 이력
- **판정**: 위반 0이면 ✅. 위반이 있으면 원인 분석
- **결과**: 265개 admit(p50 13초 / 12초), 위반 1개 / 2개였지만 KWOK Pod가 먼저 끝난 뒤 재admission된 인공물로 판단(✅). [1회차](../results/phase4-kwok/l4-tas-at-scale-run1.md) · [재현과 분석](../results/phase4-kwok/l4-tas-at-scale.md) · [test-results](test-results.md#phase-4-kwok-대규모-가짜-노드-192대-gpu-1536장)

<a id="l5"></a>
### L5. 같은 Workload 2,000개를 스케줄러별로

- **목적**: 같은 Job 집합을 Kueue, KAI Scheduler, Volcano에 각각 넣어 처리량과 지연을 비교합니다.
- **부하**: L1과 같은 Job 2,000개(Pod 4,920개). 스케줄러별 차이
  - Kueue: L1과 같음(ClusterQueue 16개, 우선순위 low/normal/high 혼합), Pod 배치는 kube-scheduler
  - KAI: 부모 Queue `kwok-pool`(GPU quota 1,536) 아래 팀 Queue 16개(quota 96, `limit` -1). Job annotation `kai.scheduler/batch-min-member` = Pod 수, 모든 Pod `train`
  - Volcano: 팀 Queue 16개(`deserved` 96, `capability` 1,536, `reclaimable: true`). Job마다 PodGroup(`minMember` = Pod 수, queue = 팀 namespace 이름), 모든 Pod `vc-normal`
  - 즉 KAI와 Volcano 실행에서는 **우선순위가 모두 같습니다.**
- **절차**: `./scripts/phase4-kwok.sh l5 kueue`, `l5 kai`, `l5 volcano`를 차례로. 한 번에 제출 → 60초, 180초, 600초 뒤 측정 → 정리
- **측정**: Job별 "Job 생성 → 그 Job의 Pod 전부가 노드에 bind(`spec.nodeName`과 `status.startTime`이 있는 Pod 중 가장 늦은 `startTime`)" 시간의 p50/p90/p99, 60초 안에 전체 bind된 Job 수, 이미 끝나 Pod 기록이 없는 Job 수, 측정 시점에 일부 Pod만 bind된 Job 수
- **판정**: 600초 안에 거의 다 처리하면 ✅. 기본 설정으로 처리가 멈추면 ⚠️
- **결과**: 600초 시점 Kueue 1,986, KAI 1,858(+58), Volcano 1,696(+279). KAI는 binder 기본 메모리 limit(200Mi)에서 OOMKilled로 멈췄고, binder 1Gi/2Gi, scheduler 2Gi/4Gi로 올려 다시 잼. 올린 명령은 (파일에서 확인 못 함)
  - [Kueue](../results/phase4-kwok/l5-kueue.md) · [KAI](../results/phase4-kwok/l5-kai.md) · [KAI binder OOM](../results/phase4-kwok/l5-kai-binder-oom.md) · [Volcano](../results/phase4-kwok/l5-volcano.md) · [test-results](test-results.md#phase-4-kwok-대규모-가짜-노드-192대-gpu-1536장)
  - `*-podscheduled-metric.md`는 측정 기준을 바꾸기 전의 이전 실행입니다([Kueue](../results/phase4-kwok/l5-kueue-podscheduled-metric.md), [Volcano](../results/phase4-kwok/l5-volcano-podscheduled-metric.md)).

<a id="l3"></a>
### L3 (실행하지 않음)

[test-plan.md](test-plan.md)의 L3(Fair Sharing 장시간 실행)은 스크립트와 결과가 없습니다.
