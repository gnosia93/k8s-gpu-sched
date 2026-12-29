# k8s-gpu-scheduling

대규모 GPU(Graphics Processing Unit) 클러스터에서 **어떤 스케줄러(또는 조합)를 써야 하는가**를 Amazon EKS(Amazon Elastic Kubernetes Service)에서 직접 테스트해 정리한 저장소입니다. 비교 대상은 [Kueue](https://kueue.sigs.k8s.io/docs/overview/), [Volcano](https://volcano.sh/en/docs/), [KAI Scheduler](https://github.com/kai-scheduler/KAI-Scheduler), Kueue + Volcano 조합입니다.

> [!NOTE]
> 표시: ✅ 테스트로 확인 · ⚠️ 동작하지만 한계 있음 · ❌ 안 됨 · 🧪 테스트 예정 또는 alpha · ➖ 기능은 있으나 미검증.
> 괄호 안은 테스트 ID입니다(S = Kueue, V = Volcano, K = KAI, KV = Kueue + Volcano, G = 실제 GPU, L = [KWOK(Kubernetes WithOut Kubelet)](https://kwok.sigs.k8s.io/) 대규모). 상세는 [docs/test-results.md](docs/test-results.md)에 있습니다.
> [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/): API(Application Programming Interface) 서버가 오브젝트 생성 시 [CEL(Common Expression Language)](https://kubernetes.io/docs/reference/using-api/cel/) 규칙으로 허용/거부하는 Kubernetes 기본 기능입니다. 1.30에서 GA(General Availability)가 됐습니다. 여기서는 Kueue를 거치지 않은 GPU Pod를 거부하는 데 씁니다([정책](manifests/kueue/04-deny-gpu-without-queue.yaml)).
> 버전: Kueue v0.21.2, Volcano v1.16.1, KAI Scheduler v0.22.0, EKS 1.35 (2026-12-29 기준 stable 최신).

## 1. 유스케이스별 추천

| # | 유스케이스 | 추천 | 대안 | 근거와 주의점 |
|---|---|---|---|---|
| 1 | **여러 팀이 GPU 풀을 나눠 쓰는 학습 클러스터**. 팀별 보장량, 남는 GPU 빌려주기, 회수, 우선순위 | **Kueue** | KAI | Kueue는 쿼터(S1), 우선순위 선점(S2), 빌려주기와 회수(S3), [Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/fair_sharing/)(S4), 실행 중 우선순위 변경(S9)이 모두 설정만으로 동작합니다. KAI도 K0, K2~K4로 같은 결과를 냈습니다. Volcano는 공정 분배에서 남는 GPU가 한 팀에 몰렸습니다(V4 ⚠️). |
| 2 | **대규모 분산 학습** (Pod 여러 개가 동시에 떠야 하는 gang, rack/block 토폴로지) | **Kueue + [TAS(Topology-Aware Scheduling)](https://kueue.sigs.k8s.io/docs/concepts/topology_aware_scheduling/)** | KAI | 기본 kube-scheduler는 deadlock이 났습니다(Phase 0, 5회 중 2회). Kueue는 Job 단위 admission으로 deadlock을 없앴습니다(S5a). TAS가 실제 노드 용량을 보고 노드가 모자라면 admission을 거부했고(S5b), rack/block 배치를 지켰습니다(S6, S6b). **조건이 있습니다.** Kueue를 거치지 않는 GPU Pod를 ValidatingAdmissionPolicy로 막아야 합니다(S7 ❌ → S7b ✅). |
| 3 | **GPU 노드 장애 시 gang 재스케줄링** | **Kueue + TAS** | - | 세 스케줄러 중 **Kueue만 장애를 감지하고 Job을 다시 실행**했습니다. 노드가 빠지자 30초 안에 Workload 전체를 evict했고, 노드가 복구되자 재실행했습니다(S8). KAI는 남은 Pod를 정리했지만 batch Job이 `backoffLimit`을 넘겨 Failed가 됐습니다. Volcano는 남은 Pod 7개가 GPU 56장을 쥔 채 계속 실행됐습니다(N1 ⚠️). |
| 4 | **GPU fragmentation 방지** | **Kueue + TAS** 또는 **KAI** | | 작은 Job 24개를 넣은 뒤, 두 스케줄러는 노드 2대를 통째로 비워 두어 8 GPU Job 2개가 바로 실행됐습니다(F1 ✅). TAS 없는 Kueue(kube-scheduler 기본 점수)와 기본 설정 Volcano는 빈 GPU 16장을 여러 노드에 흩어 놓아 8 GPU Job이 하나도 못 들어갔습니다(F1 ❌). Volcano는 [`binpack`](https://volcano.sh/en/docs/plugins/)에 GPU를 지정한 설정으로 다시 측정합니다. |
| 5 | **학습, 추론, 개발이 섞인 클러스터**. GPU 나눠 쓰기, 선점 보호 | **KAI** | Kueue + [MIG(Multi-Instance GPU)](https://docs.nvidia.com/datacenter/tesla/mig-user-guide/) | KAI만 GPU를 소수 단위로 나눠 할당했습니다([`gpu-fraction`](https://github.com/kai-scheduler/KAI-Scheduler/tree/main/docs/gpu-sharing), G3). 선점 불가 PriorityClass(100 이상)와 최소 실행 시간([`preemptMinRuntime`](https://github.com/kai-scheduler/KAI-Scheduler/tree/main/docs/queues))도 기본 기능입니다. Kueue는 MIG 프로파일을 쿼터로 관리합니다(G4는 p4d 용량 부족으로 미검증). Kueue도 alpha 기능으로 최소 실행 시간 보장과 선점 빈도 제한이 동작했습니다(S10a, S10b ✅). 다만 alpha라서 beta에서 API가 바뀔 예정입니다. |
| 6 | **이미 Volcano로 배치 작업**(Spark, MPI(Message Passing Interface) 등)을 운영 중 | **Kueue + Volcano** | Volcano 유지 | Volcano 단독은 Pod 단위 gang이 확실합니다(V0, V5). 하지만 선점이 Pod 단위라 `backoffLimit`이 작으면 Job이 깨졌고(V2 ⚠️), 공정 분배도 한쪽으로 몰렸습니다(V4 ⚠️). Kueue를 앞에 두면 Volcano 위에서 Kueue의 쿼터, 선점, TAS가 그대로 동작했습니다(KV3, KV4 ✅). Volcano 기반 작업을 그대로 둔 채 팀 정책만 Kueue로 옮길 수 있습니다. |
| 7 | **여러 클러스터나 온프레미스 GPU를 하나의 큐로 통합** | Kueue [MultiKueue](https://kueue.sigs.k8s.io/docs/concepts/multikueue/) ➖ | | 이 저장소에서는 테스트하지 않았습니다. Volcano와 KAI에는 같은 기능이 없습니다. |
| 8 | **운영을 단순하게**. 표준 kube-scheduler 유지 | **Kueue** | | Kueue는 kube-scheduler를 바꾸지 않는 Kubernetes SIG(Special Interest Group) 프로젝트입니다. Volcano와 KAI는 스케줄러를 교체합니다. |

## 2. 기능별 비교

| 필요 기능 | Kueue + TAS (+ ValidatingAdmissionPolicy) | Kueue + Volcano | Volcano 단독 | KAI 단독 |
|---|---|---|---|---|
| gang (all-or-nothing) | ✅ Job 단위 (S5a, S5b) | ✅ Job 단위 + Pod 단위 (KV1, KV2) | ✅ Pod 단위 (V0, V5) | ✅ Pod 단위 (K5) |
| 다른 Pod와 경합할 때 gang 유지 | ❌ → ValidatingAdmissionPolicy로 ✅ (S7, S7b) | ✅ bind 보류, 깨지지 않음 (KV2) | ➖ | ➖ |
| 팀별 쿼터 | ✅ (S1) | Kueue가 담당 | ✅ (V0) | ✅ (K0) |
| 우선순위 선점 | ✅ Job 단위 (S2) | ✅ Kueue가 Job 단위로 (KV3) | ⚠️ Pod 단위 evict (V2) | ✅ gang 단위 (K2) |
| 빌려주기와 회수 | ✅ (S3) | Kueue가 담당 | ✅ (V3) | ✅ (K3) |
| 남는 GPU 공정 분배 | ✅ (S4) | Kueue가 담당 | ⚠️ 한 팀에 몰림 (V4) | ✅ (K4) |
| 실행 중 우선순위 변경 | ✅ label 변경 (S9) | Kueue가 담당 | ➖ | ❌ |
| 최소 실행 시간 보장, 선점 빈도 제한 | ✅ 둘 다 alpha (S10a, S10b) | Kueue가 담당 (alpha) | ❌ | ✅ 최소 실행 시간만 (➖ 미검증) |
| 토폴로지 (rack/block) | ✅ (S6, S6b) | ✅ Kueue TAS를 Volcano가 지킴 (KV4) | ➖ HyperNode | ➖ |
| 노드 장애 후 재스케줄링 | ✅ 전체 evict 후 재실행 (S8) | ➖ (Kueue가 담당할 것으로 예상, 미검증) | ⚠️ 남은 Pod가 GPU를 쥔 채 실행 (N1) | ⚠️ 남은 Pod 정리, Job은 Failed (N1) |
| fragmentation 방지 | ✅ TAS가 모아서 배치 (F1). TAS 없으면 ❌ | ➖ Volcano binpack 설정에 따름 | ❌ 기본 설정 (F1), GPU binpack 설정은 🧪 | ✅ 기본 설정 (F1) |
| GPU 나눠 쓰기 | ⚠️ 직접 나누지 않음. [GPU Operator](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/index.html)가 MIG로 미리 나눈 조각(`nvidia.com/mig-1g.5gb` 등)이나 [time-slicing](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/gpu-sharing.html) 복제본을 **쿼터로 세기만** 함 (G3 time-slicing ✅, A100 MIG 실제 테스트 G4는 p4d 용량 부족으로 못 함) | ⚠️ Kueue와 같음 | ⚠️ 직접 나누지 않음 ([device plugin](https://github.com/NVIDIA/k8s-device-plugin) 기능 사용) | ✅ 스케줄러가 소수 단위로 나눔 (`gpu-fraction: 0.5`, G3). 메모리 격리는 없음 |
| 대규모 처리량 (노드 192대, GPU 1,536장) | 🧪 (L1, L2, L4) | | 🧪 (L5) | 🧪 (L5) |

## 3. 현재까지의 결론 (2026-12-29)

- **대규모 GPU 클러스터의 기본 선택은 Kueue + TAS입니다. 여기에 ValidatingAdmissionPolicy로 Kueue를 거치지 않는 GPU Pod를 막습니다.** 확인한 내용은 다음과 같습니다.
  - gang: deadlock 없음, 노드 부족 시 admission 거부
  - 팀 간 쿼터와 우선순위, 빌려주기와 회수, 공정 분배
  - fragmentation 방지
  - 노드 장애 후 재실행
  - 선점 보호(alpha)

  네 구성 중 이 항목들을 모두 통과한 것은 이 구성뿐입니다.
- **TAS는 선택이 아니라 필수입니다.** TAS를 끄면 다음 문제가 생겼습니다.
  - 노드가 모자랄 때 GPU를 쥔 채 놀았습니다(S5c).
  - 빈 GPU가 흩어졌습니다(F1).
- **Kueue + Volcano 조합**은 Volcano 기반 작업이 이미 있거나, TAS를 쓸 수 없는 환경에서 의미가 있습니다.
  - Volcano가 Pod를 일부만 bind하지 않아서, 쿼터와 실제 노드가 어긋나도 GPU를 쥐고 노는 Pod가 없었습니다(KV1, KV2).
  - 하지만 Volcano는 Pod를 **안 띄웠을 뿐**, 자리가 없으니 Job은 계속 기다렸습니다. 그동안 Kueue는 이미 admission한 Job의 쿼터를 timeout까지 잡고 있었습니다.
  - Kueue 단독에서도 두 상황을 **처음부터 생기지 않게** 막을 수 있었습니다. TAS는 노드가 모자라면 admission 자체를 거부합니다(S5b). ValidatingAdmissionPolicy는 Kueue 밖 GPU Pod를 생성 단계에서 거부합니다(S7b). 즉 Volcano는 문제가 생긴 뒤 피해를 줄이고, TAS와 ValidatingAdmissionPolicy는 문제를 미리 막습니다.
  - 그래서 TAS와 ValidatingAdmissionPolicy를 쓸 수 있으면 Volcano를 더해서 얻는 것이 없었고, 스케줄러가 두 개가 되는 운영 부담만 생깁니다.
- **KAI 단독**은 GPU를 소수 단위로 나눠 쓰거나 선점 보호가 기본으로 필요할 때 가장 유력합니다. 쿼터, 공정 분배, gang, fragmentation 방지는 Kueue + TAS와 같은 수준이었습니다. 다만 노드 장애 시 batch Job이 실패로 끝났습니다. 실제 사용 시에는 [`podFailurePolicy`](https://kubernetes.io/docs/concepts/workloads/controllers/job/#pod-failure-policy)나 재시작 controller가 필요합니다.
- **Volcano 단독**은 팀 간 정책(공정 분배, 선점), 노드 장애, fragmentation에서 모두 상대적으로 불리했습니다.

### 남은 검증

| ID | 내용 | 상태 |
|---|---|---|
| L1~L5 | KWOK 가짜 노드 192대(GPU 1,536장)에서 처리량, 대량 선점, 대규모 TAS, Kueue / KAI / Volcano 비교 | 진행 중 |
| F1 | Volcano `binpack.resources: nvidia.com/gpu` 설정으로 재측정 | 예정 |
| G4 | A100 MIG + Kueue MIG 쿼터. 2026-12-29 12:44 UTC(Coordinated Universal Time)에 다시 시도했지만 p4d.24xlarge `InsufficientInstanceCapacity`(ap-northeast-2b, 2d) | **미검증** (매니페스트와 스크립트만 준비: [kueue-mig.yaml](manifests/gpu/kueue-mig.yaml), [phase3-g4-mig.sh](scripts/phase3-g4-mig.sh)) |

## 4. 문서 구성

| 문서 | 내용 |
|---|---|
| [docs/concepts.md](docs/concepts.md) | gang scheduling, Kueue/TAS 개념, Kueue의 한계, Kueue vs KAI 기능 점검표, 대안 스케줄러 |
| [docs/test-results.md](docs/test-results.md) | 테스트 환경과 Phase별 결과표 (Phase 0~4) |
| [docs/preemption-and-extension.md](docs/preemption-and-extension.md) | 기본 기능으로 안 되는 선점 정책, Kueue 확장 API로 만드는 방법 |
| [docs/cases-and-references.md](docs/cases-and-references.md) | LG U+ 사례, 솔루션별 도입 회사와 규모 |
| [docs/observability.md](docs/observability.md) | DCGM(NVIDIA Data Center GPU Manager), eBPF(extended Berkeley Packet Filter) 기반 GPU 관측 |
| [docs/glossary.md](docs/glossary.md) | 용어 설명 |
| [docs/test-plan.md](docs/test-plan.md) | 테스트 계획, 클러스터 구성, 비용 |
| [manifests/](manifests/), [scripts/](scripts/), [results/](results/) | 매니페스트, 실행 스크립트, 원본 로그 |
