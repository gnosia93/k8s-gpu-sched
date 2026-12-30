# k8s-gpu-sched

대규모 GPU(Graphics Processing Unit) 클러스터에서 **어떤 스케줄러(또는 조합)를 써야 하는가**를 Amazon EKS(Amazon Elastic Kubernetes Service)에서 직접 테스트해 정리한 저장소입니다. 비교 대상은 [Kueue](https://kueue.sigs.k8s.io/docs/overview/), [Volcano](https://volcano.sh/en/docs/), [KAI Scheduler](https://github.com/kai-scheduler/KAI-Scheduler), Kueue + Volcano 조합입니다.

**바로 가기:** [아키텍처 다이어그램](docs/architecture.md) · 스케줄러별 아키텍처 상세: [Kueue](docs/kueue-architecture.md) · [Volcano](docs/volcano-architecture.md) · [KAI Scheduler](docs/kai-architecture.md) · [기본 정책 비교와 custom scheduling 구현 방법](docs/custom-scheduling.md) · [테스트 결과 상세](docs/test-results.md) · [이미지 다운로드 측정](docs/image-pull.md) · [블로그: 이미지 pull 가속 17가지 직접 측정](blog/eks-large-image-fast-start.md)

> [!NOTE]
> 표시: ✅ 테스트로 확인 · ⚠️ 동작하지만 한계 있음 · ❌ 안 됨 · 🧪 테스트 예정 또는 alpha · ➖ 기능은 있으나 미검증.
> 괄호 안은 테스트 ID입니다(S = Kueue, V = Volcano, K = KAI, KV = Kueue + Volcano, G = 실제 GPU, L = [KWOK(Kubernetes WithOut Kubelet)](https://kwok.sigs.k8s.io/) 대규모, I = 컨테이너 이미지 다운로드, F = fragmentation, N = 노드 장애). 상세는 [docs/test-results.md](docs/test-results.md)에 있습니다.
> [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/): API(Application Programming Interface) 서버가 오브젝트 생성 시 [CEL(Common Expression Language)](https://kubernetes.io/docs/reference/using-api/cel/) 규칙으로 허용/거부하는 Kubernetes 기본 기능입니다. 1.30에서 GA(General Availability)가 됐습니다. 여기서는 Kueue를 거치지 않은 GPU Pod를 거부하는 데 씁니다([정책](manifests/kueue/04-deny-gpu-without-queue.yaml)).
> 버전: Kueue v0.21.2, Volcano v1.16.1, KAI Scheduler v0.22.0, EKS 1.35 (2026-12-29 기준 stable 최신).

## 1. 유스케이스별 추천

| # | 유스케이스 | 추천 | 대안 | 근거와 주의점 |
|---|---|---|---|---|
| 1 | **여러 팀이 GPU 풀을 나눠 쓰는 학습 클러스터**. 팀별 보장량, 남는 GPU 빌려주기, 회수, 우선순위 | **Kueue** | KAI | Kueue는 쿼터([S1](docs/test-scenarios.md#s1)), 우선순위 선점([S2](docs/test-scenarios.md#s2)), 빌려주기와 회수([S3](docs/test-scenarios.md#s3)), [Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/fair_sharing/)([S4](docs/test-scenarios.md#s4)), 실행 중 우선순위 변경([S9](docs/test-scenarios.md#s9))이 모두 설정만으로 동작합니다. KAI도 [K0](docs/test-scenarios.md#k0), [K2](docs/test-scenarios.md#k2)~[K4](docs/test-scenarios.md#k4)로 같은 결과를 냈습니다. Volcano는 공정 분배에서 남는 GPU가 한 팀에 몰렸습니다([V4](docs/test-scenarios.md#v4) ⚠️). |
| 2 | **대규모 분산 학습** (Pod 여러 개가 동시에 떠야 하는 gang, rack/block 토폴로지) | **Kueue + [TAS(Topology-Aware Scheduling)](https://kueue.sigs.k8s.io/docs/concepts/topology_aware_scheduling/)** | KAI | 기본 kube-scheduler는 deadlock이 났습니다(Phase 0, 5회 중 2회). Kueue는 Job 단위 admission으로 deadlock을 없앴습니다([S5a](docs/test-scenarios.md#s5a)). TAS가 실제 노드 용량을 보고 노드가 모자라면 admission을 거부했고([S5b](docs/test-scenarios.md#s5b)), rack/block 배치를 지켰습니다([S6](docs/test-scenarios.md#s6), [S6b](docs/test-scenarios.md#s6b)). **조건이 있습니다.** Kueue를 거치지 않는 GPU Pod를 ValidatingAdmissionPolicy로 막아야 합니다([S7](docs/test-scenarios.md#s7) ❌ → [S7b](docs/test-scenarios.md#s7b) ✅). |
| 3 | **GPU 노드 장애 시 gang 재스케줄링** | **Kueue + TAS** | - | 세 스케줄러 중 **Kueue만 장애를 감지하고 Job을 다시 실행**했습니다. 노드가 빠지자 30초 안에 Workload 전체를 evict했고, 노드가 복구되자 재실행했습니다([S8](docs/test-scenarios.md#s8)). KAI는 남은 Pod를 정리했지만 batch Job이 `backoffLimit`을 넘겨 Failed가 됐습니다. Volcano는 남은 Pod 7개가 GPU 56장을 쥔 채 계속 실행됐습니다([N1](docs/test-scenarios.md#n1) ⚠️). |
| 4 | **GPU fragmentation 방지** | **Kueue + TAS** 또는 **KAI** | Volcano(GPU binpack 설정) | 작은 Job 24개를 넣은 뒤, 두 스케줄러는 노드 2대를 통째로 비워 두어 8 GPU Job 2개가 바로 실행됐습니다([F1](docs/test-scenarios.md#f1) ✅). TAS 없는 Kueue(kube-scheduler 기본 점수)와 기본 설정 Volcano는 빈 GPU 16장을 여러 노드에 흩어 놓아 8 GPU Job이 하나도 못 들어갔습니다([F1](docs/test-scenarios.md#f1) ❌). Volcano는 [`binpack`](https://volcano.sh/en/docs/plugins/) 인자에 `nvidia.com/gpu`를 넣고 분산 점수를 끄면 같은 결과가 나왔습니다([F1](docs/test-scenarios.md#f1) ✅). |
| 5 | **학습, 추론, 개발이 섞인 클러스터**. GPU 나눠 쓰기, 선점 보호 | **KAI** | Kueue + [MIG(Multi-Instance GPU)](https://docs.nvidia.com/datacenter/tesla/mig-user-guide/) | KAI만 GPU를 소수 단위로 나눠 할당했습니다([`gpu-fraction`](https://github.com/kai-scheduler/KAI-Scheduler/tree/main/docs/gpu-sharing), [G3](docs/test-scenarios.md#g3)). 선점 불가 PriorityClass(100 이상)와 최소 실행 시간([`preemptMinRuntime`](https://github.com/kai-scheduler/KAI-Scheduler/tree/main/docs/queues))도 기본 기능입니다. Kueue는 MIG 프로파일을 쿼터로 관리합니다([G4](docs/test-scenarios.md#g4)는 p4d 용량 부족으로 미검증). Kueue도 alpha 기능으로 최소 실행 시간 보장과 선점 빈도 제한이 동작했습니다([S10a](docs/test-scenarios.md#s10a), [S10b](docs/test-scenarios.md#s10b) ✅). 다만 alpha라서 beta에서 API가 바뀔 예정입니다. |
| 6 | **이미 Volcano로 배치 작업**(Spark, MPI(Message Passing Interface) 등)을 운영 중 | **Kueue + Volcano** | Volcano 유지 | Volcano 단독은 Pod 단위 gang이 확실합니다([V0](docs/test-scenarios.md#v0), [V5](docs/test-scenarios.md#v5)). 하지만 선점이 Pod 단위라 `backoffLimit`이 작으면 Job이 깨졌고([V2](docs/test-scenarios.md#v2) ⚠️), 공정 분배도 한쪽으로 몰렸습니다([V4](docs/test-scenarios.md#v4) ⚠️). Kueue를 앞에 두면 Volcano 위에서 Kueue의 쿼터, 선점, TAS가 그대로 동작했습니다([KV3](docs/test-scenarios.md#kv3), [KV4](docs/test-scenarios.md#kv4) ✅). Volcano 기반 작업을 그대로 둔 채 팀 정책만 Kueue로 옮길 수 있습니다. |
| 7 | **여러 클러스터나 온프레미스 GPU를 하나의 큐로 통합** | Kueue [MultiKueue](https://kueue.sigs.k8s.io/docs/concepts/multikueue/) ➖ | | 이 저장소에서는 테스트하지 않았습니다. Volcano와 KAI에는 같은 기능이 없습니다. |
| 8 | **운영을 단순하게**. 표준 kube-scheduler 유지 | **Kueue** | | Kueue는 kube-scheduler를 바꾸지 않는 Kubernetes SIG(Special Interest Group) 프로젝트입니다. Volcano와 KAI는 스케줄러를 교체합니다. |

## 2. 기능별 비교

| 필요 기능 | Kueue + TAS (+ ValidatingAdmissionPolicy) | Kueue + Volcano | Volcano 단독 | KAI 단독 |
|---|---|---|---|---|
| gang (all-or-nothing, [Job 단위와 Pod 단위](docs/concepts.md#gang-scheduling의-job-단위와-pod-단위)) | ✅ Job 단위 ([S5a](docs/test-scenarios.md#s5a), [S5b](docs/test-scenarios.md#s5b)) | ✅ Job 단위 + Pod 단위 ([KV1](docs/test-scenarios.md#kv1), [KV2](docs/test-scenarios.md#kv2)) | ✅ Pod 단위 ([V0](docs/test-scenarios.md#v0), [V5](docs/test-scenarios.md#v5)) | ✅ Pod 단위 ([K5](docs/test-scenarios.md#k5)) |
| 다른 Pod와 경합할 때 gang 유지 | ❌ → ValidatingAdmissionPolicy로 ✅ ([S7](docs/test-scenarios.md#s7), [S7b](docs/test-scenarios.md#s7b)) | ✅ bind 보류, 깨지지 않음 ([KV2](docs/test-scenarios.md#kv2)) | ➖ | ➖ |
| 팀별 쿼터 | ✅ ([S1](docs/test-scenarios.md#s1)) | Kueue가 담당 | ✅ ([V0](docs/test-scenarios.md#v0)) | ✅ ([K0](docs/test-scenarios.md#k0)) |
| 우선순위 선점 | ✅ Job 단위 ([S2](docs/test-scenarios.md#s2)) | ✅ Kueue가 Job 단위로 ([KV3](docs/test-scenarios.md#kv3)) | ⚠️ Pod 단위 evict ([V2](docs/test-scenarios.md#v2)) | ✅ gang 단위 ([K2](docs/test-scenarios.md#k2)) |
| 빌려주기와 회수 | ✅ ([S3](docs/test-scenarios.md#s3)) | Kueue가 담당 | ✅ ([V3](docs/test-scenarios.md#v3)) | ✅ ([K3](docs/test-scenarios.md#k3)) |
| 남는 GPU 공정 분배 | ✅ ([S4](docs/test-scenarios.md#s4)) | Kueue가 담당 | ⚠️ 한 팀에 몰림 ([V4](docs/test-scenarios.md#v4)) | ✅ ([K4](docs/test-scenarios.md#k4)) |
| 실행 중 우선순위 변경 (operator로 확장) | ✅ label 변경 ([S9](docs/test-scenarios.md#s9), [S11](docs/test-scenarios.md#s11)) | ✅ Kueue가 담당 | ⚠️ PodGroup 변경은 유지되지만 선점이 Pod 단위라 gang이 반쯤 남음 ([V9](docs/test-scenarios.md#v9), [V11](docs/test-scenarios.md#v11)) | ⚠️ 변경은 되돌려짐([K9](docs/test-scenarios.md#k9)). Pending Job 재생성으로는 동작 ([K11](docs/test-scenarios.md#k11)) |
| 최소 실행 시간 보장, 선점 빈도 제한 | ✅ 둘 다 alpha ([S10a](docs/test-scenarios.md#s10a), [S10b](docs/test-scenarios.md#s10b)) | Kueue가 담당 (alpha) | ❌ | ✅ 최소 실행 시간만 (➖ 미검증) |
| 토폴로지 (rack/block) | ✅ ([S6](docs/test-scenarios.md#s6), [S6b](docs/test-scenarios.md#s6b)) | ✅ Kueue TAS를 Volcano가 지킴 ([KV4](docs/test-scenarios.md#kv4)) | ➖ HyperNode | ➖ |
| 노드 장애 후 재스케줄링 | ✅ 전체 evict 후 재실행 ([S8](docs/test-scenarios.md#s8)) | ➖ (Kueue가 담당할 것으로 예상, 미검증) | ⚠️ 남은 Pod가 GPU를 쥔 채 실행 ([N1](docs/test-scenarios.md#n1)) | ⚠️ 남은 Pod 정리, Job은 Failed ([N1](docs/test-scenarios.md#n1)) |
| fragmentation 방지 | ✅ TAS가 모아서 배치 ([F1](docs/test-scenarios.md#f1)). TAS 없으면 ❌ | ➖ Volcano binpack 설정에 따름 | ❌ 기본 설정 / ✅ `binpack.resources: nvidia.com/gpu` 설정 ([F1](docs/test-scenarios.md#f1)) | ✅ 기본 설정 ([F1](docs/test-scenarios.md#f1)) |
| GPU 나눠 쓰기 | ⚠️ 직접 나누지 않음. [GPU Operator](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/index.html)가 MIG로 미리 나눈 조각(`nvidia.com/mig-1g.5gb` 등)이나 [time-slicing](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/gpu-sharing.html) 복제본을 **쿼터로 세기만** 함 ([G3](docs/test-scenarios.md#g3) time-slicing ✅, A100 MIG 실제 테스트 [G4](docs/test-scenarios.md#g4)는 p4d 용량 부족으로 못 함) | ⚠️ Kueue와 같음 | ⚠️ 직접 나누지 않음 ([device plugin](https://github.com/NVIDIA/k8s-device-plugin) 기능 사용) | ✅ 스케줄러가 소수 단위로 나눔 (`gpu-fraction: 0.5`, [G3](docs/test-scenarios.md#g3)). 메모리 격리는 없음 |
| 대규모 처리량 (KWOK 가짜 노드 192대, GPU 1,536장에 batch/v1 Job 2,000개(Pod 4,920개) 일괄 제출) | ✅ Job 2,000개를 10분 안에 99% bind ([L1](docs/test-scenarios.md#l1), [L5](docs/test-scenarios.md#l5)). `waitForPodsReady.blockAdmission`은 꺼야 함. 대량 선점 ✅ ([L2](docs/test-scenarios.md#l2)), 대규모 TAS ✅ ([L4](docs/test-scenarios.md#l4), rack 위반처럼 보인 건은 KWOK Pod가 선점 전에 끝난 인공물) | ➖ | ✅ 99% ([L5](docs/test-scenarios.md#l5)) | ⚠️ binder 기본 메모리로는 OOMKilled. resource를 올린 뒤 96% ([L5](docs/test-scenarios.md#l5)) |

## 3. 결론 (2026-12-29)

- **대규모 GPU 클러스터의 기본 선택은 Kueue + TAS입니다. 여기에 ValidatingAdmissionPolicy로 Kueue를 거치지 않는 GPU Pod를 막습니다.** 확인한 내용은 다음과 같습니다.
  - gang: deadlock 없음, 노드 부족 시 admission 거부
  - 팀 간 쿼터와 우선순위, 빌려주기와 회수, 공정 분배
  - fragmentation 방지
  - 노드 장애 후 재실행
  - 선점 보호(alpha)

  네 구성 중 이 항목들을 모두 통과한 것은 이 구성뿐입니다.
- **TAS는 선택이 아니라 필수입니다.** TAS를 끄면 다음 문제가 생겼습니다.
  - 노드가 모자랄 때 GPU를 쥔 채 놀았습니다([S5c](docs/test-scenarios.md#s5c)).
  - 빈 GPU가 흩어졌습니다([F1](docs/test-scenarios.md#f1)).
- **Kueue + Volcano 조합**은 Volcano 기반 작업이 이미 있거나, TAS를 쓸 수 없는 환경에서 의미가 있습니다.
  - Volcano가 Pod를 일부만 bind하지 않아서, 쿼터와 실제 노드가 어긋나도 GPU를 쥐고 노는 Pod가 없었습니다([KV1](docs/test-scenarios.md#kv1), [KV2](docs/test-scenarios.md#kv2)).
  - 하지만 Volcano는 Pod를 **안 띄웠을 뿐**, 자리가 없으니 Job은 계속 기다렸습니다. 그동안 Kueue는 이미 admission한 Job의 쿼터를 timeout까지 잡고 있었습니다.
  - Kueue 단독에서도 두 상황을 **처음부터 생기지 않게** 막을 수 있었습니다. TAS는 노드가 모자라면 admission 자체를 거부합니다([S5b](docs/test-scenarios.md#s5b)). ValidatingAdmissionPolicy는 Kueue 밖 GPU Pod를 생성 단계에서 거부합니다([S7b](docs/test-scenarios.md#s7b)). 즉 Volcano는 문제가 생긴 뒤 피해를 줄이고, TAS와 ValidatingAdmissionPolicy는 문제를 미리 막습니다.
  - 그래서 TAS와 ValidatingAdmissionPolicy를 쓸 수 있으면 Volcano를 더해서 얻는 것이 없었고, 스케줄러가 두 개가 되는 운영 부담만 생깁니다.
- **KAI 단독**은 GPU를 소수 단위로 나눠 쓰거나 선점 보호가 기본으로 필요할 때 가장 유력합니다. 쿼터, 공정 분배, gang, fragmentation 방지는 Kueue + TAS와 같은 수준이었습니다. 다만 노드 장애 시 batch Job이 실패로 끝났습니다. 실제 사용 시에는 [`podFailurePolicy`](https://kubernetes.io/docs/concepts/workloads/controllers/job/#pod-failure-policy)나 재시작 controller가 필요합니다.
- **Volcano 단독**은 팀 간 정책(공정 분배, 선점)과 노드 장애에서 상대적으로 불리했습니다. fragmentation은 기본 설정에서는 불리했지만, binpack에 GPU를 지정하면 해결됐습니다([F1](docs/test-scenarios.md#f1)).
- **대규모(가짜 노드 192대, Job 2,000개)에서는 세 스케줄러 모두 10분 안에 96~99%를 처리했습니다([L5](docs/test-scenarios.md#l5)).** 처리량은 결정적인 차이가 아니었습니다. 다만 기본 설정 그대로는 안 됩니다. Kueue는 `waitForPodsReady.blockAdmission`을 꺼야 하고(켜면 54 / 2,000), KAI는 binder resource를 올려야 합니다(OOMKilled).
- **마감 시각 기반 우선순위 올리기는 Kueue가 가장 쉽습니다.** label 하나를 바꾸는 operator로 됩니다([S11](docs/test-scenarios.md#s11)). Volcano도 PodGroup을 바꾸면 되지만, 선점이 Pod 단위라 gang이 반쯤 남습니다([V11](docs/test-scenarios.md#v11)). KAI는 아직 시작하지 않은 Job을 다시 만드는 방식으로만 됩니다([K11](docs/test-scenarios.md#k11)). 정렬 규칙 자체를 바꾸려면 Volcano·KAI·kube-scheduler는 plugin을 넣어 이미지를 다시 빌드해야 하고, Kueue는 plugin이 없어 API 수준 확장만 씁니다([custom-scheduling.md](docs/custom-scheduling.md)).
- **학습 시작 시간은 스케줄러보다 이미지 경로가 더 크게 좌우했습니다.** 10GB 이미지를 노드 128대가 받을 때 public registry + NAT gateway는 13분, private ECR + VPC endpoint는 4.6분이었습니다([I1](docs/test-scenarios.md#i1)). 미리 받아 두면 1초입니다. 노드 하나의 pull 시간은 SOCI parallel pull과 gp3 1000 MiB/s를 함께 쓸 때 257초에서 62초로 줄었습니다([I2](docs/test-scenarios.md#i2)).

> [!NOTE]
> **테스트 환경은 2026-12-29 17:16 UTC에 모두 삭제했습니다.** EKS 클러스터 `k8s-gpu-sched`(node group 9개, KWOK 가짜 노드 포함), eksctl이 만든 VPC·NAT gateway·보안 그룹·IAM role, 추가로 만든 AZ 2c subnet, 이미지 pull 측정용 VPC endpoint와 private ECR repository `i1/pytorch-training`이 대상입니다. 다시 만들려면 `eksctl create cluster -f infra/cluster.yaml`부터 [docs/test-plan.md](docs/test-plan.md) 순서대로 진행합니다.
>
> **이미지 pull 방법별 측정([I2](docs/test-scenarios.md#i2))용 환경도 2026-12-29에 모두 삭제했습니다.** 대상은 다음과 같습니다.
> - 측정용 클러스터(`infra/cluster-pull.yaml`)와 node group, VPC endpoint
> - EBS snapshot과 Fast Snapshot Restore, launch template
> - FSx for Lustre와 보안 그룹, S3 bucket
> - ECR repository `i2/*`와 `ecr-public/*`, pull through cache rule
> - IAM role과 정책

### 남은 검증

| ID | 내용 | 상태 |
|---|---|---|
| [G4](docs/test-scenarios.md#g4) | MIG + Kueue MIG 쿼터. 2026-12-29에 On-Demand p4d(2b, 2d), p5(2a), p5en(2a), p6-b300(2c, subnet 추가)를 모두 시도했지만 `InsufficientInstanceCapacity`. p5 Spot은 확보했으나 스크립트 대기 조건 버그로 측정 전에 노드를 내렸고, 이후 **보류**하기로 함([용량 확인 방법](docs/gpu-capacity-check.md)) | **미검증** (매니페스트와 스크립트만 준비: [kueue-mig.yaml](manifests/gpu/kueue-mig.yaml), [phase3-g4-mig.sh](scripts/phase3-g4-mig.sh)) |

## 4. 실행 중 우선순위 올리기: operator로 확장하는 방법

**예: "이번 주말까지 끝내야 하는 작업"의 우선순위를 마감이 가까워질수록 올리기**

세 스케줄러 모두 이 정책을 기본 기능으로 제공하지 않습니다. 하지만 Kubernetes에서는 운영자가 **operator(controller)**를 직접 만들어 기능을 넣을 수 있습니다. operator는 Job에 붙은 마감 시각을 보고 주기적으로 우선순위 필드를 바꿉니다. 이때 핵심은 **스케줄러가 "실행 중에 바꿔도 되는" 우선순위 필드를 제공하는가**입니다.

| 스케줄러 | operator가 바꿀 필드 | 결과 | 스케줄러 수정 필요 | 근거 |
|---|---|---|---|---|
| Kueue | Job label `kueue.x-k8s.io/priority-class` | ✅ 바꾸면 바로 Workload 우선순위에 반영되고 선점까지 일어남 | 없음 | [S9](docs/test-scenarios.md#s9), [S11](docs/test-scenarios.md#s11) |
| Kueue (alpha) | Workload `spec.priorityBoost` (feature gate `PriorityBoost`) | ➖ 우선순위에 숫자를 더하는 방식. 단계(class)가 아니라 연속값으로 올릴 수 있음 | 없음 | CRD(CustomResourceDefinition) 확인만 |
| KAI Scheduler | PodGroup `spec.priorityClassName` | ⚠️ KAI pod-grouper가 15초 안에 원래 값으로 되돌림. 되돌리기 전 잠깐 사이에 선점이 일어나기도 했지만 믿고 쓸 수 없음 | 있음 | [K9](docs/test-scenarios.md#k9) |
| KAI Scheduler | Job label `priorityClassName` | ❌ 이미 만들어진 PodGroup에 반영되지 않음 | 있음 | [K9](docs/test-scenarios.md#k9) |
| KAI Scheduler | **Pending Job을 높은 PriorityClass로 다시 만들기** | ✅ controller가 Pod가 하나도 bind되지 않은 Job만 delete → create. gang 단위로 선점하고 실행됨. 실행 중인 Job은 건너뜀 | 없음 | [K11](docs/test-scenarios.md#k11) |
| Volcano | PodGroup `spec.priorityClassName` | ⚠️ 변경이 유지되고 선점도 일어남(controller로 [V11](docs/test-scenarios.md#v11) 확인). 다만 낮은 우선순위 gang 2개에서 Pod를 하나씩만 evict해서, 남은 Pod가 GPU를 쥔 채 기다림 | 없음(선점을 Job 단위로 하려면 Volcano Job의 `policies`로 보완) | [V9](docs/test-scenarios.md#v9), [V11](docs/test-scenarios.md#v11) |
| Coscheduling 플러그인 | Pod `spec.priority` | ❌ Pod의 priority는 생성 후 바꿀 수 없음(immutable) | 있음 | Kubernetes API(Application Programming Interface) 규칙 |

**operator 구성 (Kueue 기준, [S11](docs/test-scenarios.md#s11)에서 동작 확인)**

```yaml
# 사용자는 Job에 마감 시각만 적는다
metadata:
  labels:
    kueue.x-k8s.io/queue-name: lq-team-a
    kueue.x-k8s.io/priority-class: normal
  annotations:
    example.com/deadline: "2027-01-02T15:00:00Z"
```

operator의 reconcile 로직은 다음과 같습니다([scripts/deadline-priority-controller.sh](scripts/deadline-priority-controller.sh), kubectl로 만든 최소 구현).

1. `example.com/deadline` annotation이 있고 아직 끝나지 않은 Job을 찾습니다.
2. 남은 시간이 24시간 이하면 `high`, 72시간 이하면 `normal`로 정합니다. 시간 기준은 바꿀 수 있습니다.
3. 지금보다 높을 때만 `kueue.x-k8s.io/priority-class` label을 바꿉니다. 올리기만 하고 내리지 않습니다.
4. Kueue가 바뀐 우선순위로 대기 순서를 다시 정하고, 필요하면 낮은 우선순위 Job을 선점합니다.

[S11](docs/test-scenarios.md#s11)에서는 마감 5분 전인 Job만 `normal`(500)에서 `high`(1000)로 올라갔고, 바로 같은 팀의 normal Job을 선점해 실행됐습니다. 마감이 5일 남은 Job은 그대로였습니다. 실제 운영에서는 다음을 함께 고려해야 합니다.
- [controller-runtime](https://github.com/kubernetes-sigs/controller-runtime)(Go) 같은 프레임워크로 Job을 watch하는 operator로 만듭니다. **샘플: [operators/deadline-priority/](operators/deadline-priority/)**(소스코드, 단위 테스트, kind에서 Kueue와 함께 돌린 e2e 시험 10개 통과)
- 누가 마감을 적을 수 있는지 제한합니다. 모든 Job이 마감을 적으면 우선순위가 의미가 없어집니다. [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/)나 팀별 한도로 막습니다. 샘플에는 둘 다 들어 있습니다(namespace opt-in, 형식 검사, namespace마다 `high`로 올릴 수 있는 Job 수 제한).
- 우선순위가 올라가 다른 Job이 연달아 선점되지 않도록 [PreemptionLimit](https://github.com/kubernetes-sigs/kueue/tree/main/keps/16925-preemption-limits)([S10b](docs/test-scenarios.md#s10b))이나 최소 실행 시간 보장([S10a](docs/test-scenarios.md#s10a))과 함께 씁니다.

**operator로 안 되는 스케줄러에서의 선택지**
- **KAI Scheduler:** 우선순위를 바꿀 공식 방법이 없습니다. 선택지는 두 가지입니다.
  - operator가 **아직 시작하지 않은(Pending) Job**을 더 높은 PriorityClass로 다시 만듭니다. 잃을 진행 상황이 없어서 안전합니다([K11](docs/test-scenarios.md#k11) ✅, `BACKEND=kai`). 이미 실행 중인 Job은 checkpoint로 이어 가야 합니다.
  - KAI 스케줄러 plugin을 Go로 작성해 annotation의 마감 시각을 직접 읽게 합니다. 외부 plugin을 꽂는 방법이 없어 KAI를 fork하거나 직접 빌드해야 합니다([예제 코드](docs/custom-scheduling.md#4-2-kai-scheduler)).
- **Volcano:** operator가 PodGroup `spec.priorityClassName`을 바꾸면 됩니다([V9](docs/test-scenarios.md#v9), controller로 [V11](docs/test-scenarios.md#v11), `BACKEND=volcano`). 다만 선점이 Pod 단위라 쫓겨난 gang의 나머지 Pod가 GPU를 계속 쥡니다. batch/v1 Job 대신 Volcano Job을 쓰고 `policies`에 `PodEvicted → RestartJob`을 넣어 gang 전체를 다시 시작하게 하는 방법이 있습니다(미검증).
- **Kueue + Volcano/KAI 조합:** 우선순위와 선점을 Kueue가 맡으므로 Kueue 방식(label 변경) 그대로 쓸 수 있습니다([KV3](docs/test-scenarios.md#kv3)에서 Kueue 선점이 Volcano Pod에도 동작함을 확인).

## 5. 대규모 학습의 빠른 시작: 컨테이너 이미지 다운로드

gang scheduling에서는 **이미지를 가장 늦게 받은 노드 하나가 학습 시작 시간을 정합니다.** 노드 64대가 10GB 이미지를 동시에 받으면 640GB가 registry에서 한꺼번에 나갑니다. 그런데 비교한 스케줄러(Kueue, Volcano, KAI) 중 이미지 다운로드를 줄여 주는 것은 없습니다. kube-scheduler의 `ImageLocality`도 점수만 조금 더 줄 뿐이고, Kueue TAS가 노드를 고정하면 그마저 영향이 없습니다. 그래서 **registry, 노드, 이미지 쪽에서 풀어야 합니다.**

| 순서 | 방법 | 효과 | 측정 ([I2](docs/test-scenarios.md#i2), 새 노드 1대, 10.2GB 이미지, "Pod 생성 → 컨테이너 시작") |
|---|---|---|---|
| 기준 | **아무것도 적용하지 않음**: m6i.xlarge, gp3 기본값(3000 IOPS, 125 MiB/s), EKS AL2023 기본 containerd, private ECR + VPC endpoint | - | **257s** (m5.xlarge는 270s) |
| 1 | 같은 리전 Amazon ECR(Elastic Container Registry) + VPC(Virtual Private Cloud) endpoint, 외부 이미지는 ECR pull through cache | NAT gateway 대역폭과 비용을 피합니다 | 노드 128대까지 시간이 늘지 않음([I1](docs/test-scenarios.md#i1)). pull through cache는 노드 하나의 시간을 바꾸지 않음(255s) |
| 2 | 이미지를 작게, 모델 가중치와 데이터는 이미지 밖(S3, FSx for Lustre)으로 | 받는 양 자체가 줄어듭니다 | slim image 3.07GB: **67s**(기준 257s의 약 1/4).<br>모델 weight 10 GiB를 Pod에서 끝까지 읽는 시간: [Mountpoint for Amazon S3](docs/image-pull.md#mountpoint-for-amazon-s3란) **9s**, FSx for Lustre 첫 읽기 63s / 다음 18s, `aws s3 cp`로 노드 디스크에 받기 68s |
| 3 | SOCI(Seekable OCI) parallel pull mode + **빠른 디스크**(gp3 1000 MiB/s 또는 NVMe) | 이미지 한 개를 병렬로 받고 풉니다 | 기준 257s →<br>SOCI parallel pull만: 277s(효과 없음)<br>디스크만(gp3 1000 MiB/s): 148s<br>**둘 다: 62s(4.1배 빠름)** |
| 4 | 학습 이미지 미리 받기(EBS 스냅샷 data volume, DaemonSet pre-pull) | Job이 오기 전에 노드에 이미지가 있습니다 | **DaemonSet pre-pull**: 노드가 들어온 뒤 DaemonSet이 이미지를 받는 데 270s. 그 뒤에 온 학습 Pod는 **0~1s**에 시작<br>**EBS snapshot**(Bottlerocket data volume): 이미지가 이미 들어 있는 디스크로 노드를 띄우므로 학습 Pod가 **5s**에 시작합니다. 하지만 snapshot으로 만든 EBS volume은 데이터를 **처음 읽을 때** S3에서 가져와서 느립니다. 그래서 컨테이너 안에서 PyTorch 파일을 처음 읽는 `import torch`가 **75s** 걸렸습니다(이미지를 직접 받은 노드에서는 2.1s). 시작은 빠르지만 학습 코드가 뜨기까지는 오래 걸리는 셈입니다<br>**EBS snapshot + Fast Snapshot Restore**: 시작 **0s**, `import torch` **6.2s** |
| 5 | 노드가 수백 대면 P2P(Peer-to-Peer) 배포(Dragonfly, Spegel) | 노드끼리 layer를 나눠 받아 registry 트래픽이 줄어듭니다 | peer에서 받았지만 노드 하나의 시간은 줄지 않음(Spegel 254s, Dragonfly 428s) |
| - | Kueue `waitForPodsReady.timeout`을 가장 느린 pull 시간보다 길게 | 이미지를 받는 중인 gang이 timeout으로 evict되지 않습니다 | |

> [!NOTE]
> **EBS snapshot 방식에서 시작은 5초인데 `import torch`는 왜 75초인가**
>
> Bottlerocket 노드에는 EBS volume이 두 개 있습니다.
>
> | volume | 들어 있는 것 | [I2-14b](docs/test-scenarios.md#i2-14b)에서 |
> |---|---|---|
> | root volume(`/dev/xvda`) | Bottlerocket OS(운영체제)만. 읽기 전용 | AMI 그대로 |
> | data volume(`/dev/xvdb`) | **컨테이너 이미지 전부**(containerd 저장소)와 Pod 데이터 | 이미지를 받아 둔 EBS snapshot으로 만듦 |
>
> 컨테이너 시작에 필요한 정보와 PyTorch 파일은 **둘 다 같은 data volume**에 있습니다. 차이는 **얼마나 읽느냐**입니다.
> - **컨테이너 시작(5s)**: containerd는 "이미지가 이미 있다"는 목록 정보를 읽고, 이미 풀려 있는 이미지 디렉터리를 컨테이너에 연결(mount)하기만 합니다. 읽는 양이 적어서 snapshot에서 가져올 블록도 적습니다.
> - **`import torch`(75s)**: PyTorch·CUDA 라이브러리 파일 수 GB를 실제로 읽습니다. snapshot에서 만든 volume은 블록을 **처음 읽을 때** S3에서 가져오므로([EBS 문서](https://docs.aws.amazon.com/ebs/latest/userguide/initalize-volume.html)) 이때 느립니다.
> - 둘 다 노드가 정해진 뒤의 일이라 스케줄링과는 관계가 없습니다.
>
> **한 번 읽은 블록은 그 volume에 남으므로, 같은 노드의 다음 Pod부터는 빠를 것입니다**(EBS 문서 기준. 이 저장소에서는 같은 노드의 두 번째 실행을 재지 않았고, 비교값 2.1s는 이미지를 직접 받은 다른 노드([I2-11](docs/test-scenarios.md#i2-11))에서 잰 값입니다). 하지만 **새 노드는 매번 처음부터**입니다. 노드마다 snapshot에서 새 volume을 만들기 때문입니다. 노드가 수시로 늘고 주는 GPU 클러스터에서는 대부분의 학습 Pod가 이 "처음"에 해당합니다. 그래서 Fast Snapshot Restore를 켭니다. 켜면 volume이 처음부터 다 준비된 상태로 만들어져서, 새 노드에서도 `import torch`가 6.2s였습니다([I2-14c](docs/test-scenarios.md#i2-14c)).

**FSR 없이 snapshot만 써도 SOCI + 빠른 디스크와 비슷합니다.** "Pod 생성 → 첫 `import torch` 끝"으로 맞추면 기준 약 259s, SOCI parallel pull + gp3 1000 MiB/s 약 64s, EBS snapshot(FSR 없음, gp3 기본값) 약 80s, snapshot + FSR 약 6s입니다. 다만 snapshot 쪽은 학습이 더 많은 파일을 읽을수록 느려지고, 이미지가 바뀔 때마다 snapshot을 다시 만들어야 합니다. 노드 1대에서 잰 값이고 조건과 주의점은 [image-pull.md](docs/image-pull.md#fsr-없는-ebs-snapshot-vs-soci-parallel-pull--빠른-디스크)에 있습니다.

**측정 결과 ([I1](docs/test-scenarios.md#i1)):** 이미지가 없는 새 노드(m5.xlarge, gp3 기본값) N대에 Pod를 하나씩 놓고, 모든 노드가 10.2GB 학습 이미지를 **동시에** 받게 했습니다. 이미지를 어디서 받느냐(경로)만 바꿔 두 번 쟀습니다.

- **무엇을 쟀나**: Pod를 만든 순간부터 그 Pod의 컨테이너가 실제로 시작된 순간까지입니다. 그 사이에 노드가 10.2GB 이미지를 받습니다.
- **스케줄러는 쓰지 않았습니다.** 보통은 스케줄러가 Pod를 놓을 노드를 고르지만, 여기서는 Pod를 만들 때 "이 노드에서 돌아라"를 직접 적었습니다(Pod `spec.nodeName`). 노드를 고르는 시간이 0에 가까우므로 잰 시간은 거의 다 **이미지를 받는 시간**입니다. 노드마다 Pod를 정확히 하나씩 놓으려는 목적도 있습니다.
- 끝 시각은 Kubernetes가 Pod 상태에 기록하는 컨테이너 시작 시각(`startedAt`)입니다. 테스트 Pod에는 "이 검사를 통과해야 준비 완료"라는 설정(readiness probe)이 없어서, 컨테이너가 시작되는 순간 Pod도 준비 완료(Ready)가 됩니다.
- 두 값 모두 **Pod를 만든 시각부터 잰 경과 시간**입니다. 더하는 값이 아닙니다. Pod N개는 한 번의 `kubectl apply`로 거의 동시에 만들었습니다.
- **Pod 하나(중간값)**: Pod마다 "Pod 생성 → 컨테이너 Running"을 재서 가운데 값(p50, 50번째 백분위수)을 적었습니다. 보통 노드 하나가 걸린 시간입니다.
- **gang 전체**: 첫 Pod 생성부터 **가장 늦은** Pod의 컨테이너가 Running이 될 때까지입니다. 분산 학습은 Pod가 모두 떠야 시작하므로 실제로 기다리는 시간은 이 값입니다. 예를 들어 8대, VPC endpoint의 276s와 279s는 "보통 노드는 276초, 가장 느린 노드는 279초에 끝났다"는 뜻입니다. 3초가 따로 더 걸린 단계가 있는 것이 아닙니다. 즉 Pod 8개 각각의 값을 늘어놓았을 때 가운데 값이 276초, 8개가 모두 뜨기까지(거의 최댓값)가 279초입니다.
- **스케줄링 시간은 들어 있지 않습니다.** 위에서처럼 노드를 직접 정했으므로, 276초·279초는 대부분 노드가 이미지를 받아 압축을 풀고 디스크에 쓰는 시간입니다. 실제 학습 Job이라면 이 앞에 스케줄링 시간(Kueue admission, kube-scheduler나 Volcano·KAI의 bind)이 더해집니다.

<details>
<summary><b>Pod 하나에 어떤 시각이 찍히나 (샘플)</b></summary>

I1과 같은 방식(`nodeName` 지정)으로 로컬 kind 클러스터에서 Pod 하나를 띄워 찍었습니다. 이미지는 401MB짜리라 시간은 짧지만, 찍히는 항목은 같습니다([원본](results/i1-image-pull/event-sample.md)).

| 시각 | 어디에 기록되나 | 항목 | 뜻 |
|---|---|---|---|
| 07:01:04 | Pod `metadata` | `creationTimestamp` | Pod 생성. **측정 시작** |
| 07:01:04 | event(kubelet) | `Pulling` | 노드가 이미지를 받기 시작 |
| 07:01:37 | event(kubelet) | `Pulled` | "Successfully pulled image ... **in 32.432s**". 받는 데 걸린 시간이 message에 들어 있음 |
| 07:01:37 | event(kubelet) | `Created`, `Started` | 컨테이너 만들고 시작 |
| 07:01:37 | Pod `status.containerStatuses` | `state.running.startedAt` | 컨테이너 시작 시각. **측정 끝** → 33초 |
| 07:01:37 | Pod `status.conditions` | `Ready` | readiness probe가 없어서 컨테이너 시작과 같은 시각 |

- `startedAt`은 event가 아니라 **Pod status**에 기록됩니다(`kubectl get pod -o yaml`). event(`kubectl get events`)는 kubelet이 남기는 기록이고, I1 스크립트는 `Pulled` event의 message에서 pull 시간도 함께 읽었습니다.
- **`Scheduled` event가 없습니다.** 스케줄러를 거치지 않았기 때문입니다. `nodeName` 없이 만든 Pod에는 맨 앞에 `Scheduled  default-scheduler  Successfully assigned ... to <노드>`가 찍힙니다. 실제 학습 Job이라면 `creationTimestamp`와 이 `Scheduled` 사이가 스케줄링 시간입니다.

</details>

| 노드 수 | public ECR + NAT gateway<br>Pod 하나(중간값) | public ECR + NAT gateway<br>**gang 전체** | private ECR + VPC endpoint<br>Pod 하나(중간값) | private ECR + VPC endpoint<br>**gang 전체** |
|---|---|---|---|---|
| 8 | 279s | 281s | 276s | 279s |
| 16 | 278s | 284s | 275s | 277s |
| 32 | 294s | 498s | 275s | 282s |
| 64 | 346s | 712s | 274s | 279s |
| 128 | 456s | **789s(13분)** | 273s | **279s(4.6분)** |

같은 이미지를 **이미 받아 둔** 노드 8대에서 다시 시작하면 gang 전체가 **1초** 안에 떴습니다([I1c](docs/test-scenarios.md#i1c)).

- NAT gateway 경로는 32대부터 늘어졌고, 128대에서 13분이 걸렸습니다. VPC endpoint 경로는 128대까지 그대로였습니다.
- 노드 하나의 상한은 약 275초(약 37MB/s)였습니다. 네트워크가 아니라 노드 안의 압축 해제와 디스크 쓰기에서 정해지는 값이라([I3](docs/test-scenarios.md#i3)), 이보다 빠르게 하려면 SOCI·NVMe·미리 받기가 필요합니다.
- Kueue `waitForPodsReady.timeout`(이 저장소 설정 2분)은 이 시간보다 길어야 합니다.

**방법별 측정 ([I2](docs/test-scenarios.md#i2)):** 위 방법을 하나씩 켜고 새 노드 1대(m6i.xlarge, P2P는 2대)에서 같은 이미지를 받았습니다. **노드 하나에서는 디스크(압축 해제와 쓰기)가 병목**이라, 디스크를 올리지 않으면 SOCI, pull through cache, P2P 모두 빨라지지 않았습니다. 결과 표, 해석, 방법마다의 설정과 명령어는 [docs/image-pull.md](docs/image-pull.md#방법별-측정-i2)에 있습니다. pull을 단계별로 나눠 재 보면([I3](docs/test-scenarios.md#i3)) gp3 기본값에서는 디스크 쓰기(압축 blob + 압축을 푼 20GB), gp3 1000 MiB/s에서는 gzip 압축 해제(CPU 코어 1개, 132초)가 병목이었습니다. 그래서 디스크와 SOCI parallel pull을 함께 올려야 네트워크 시간(62초)까지 내려갑니다([단계별 시간](docs/image-pull.md#단계별-시간-i3)).

## 6. 문서 구성

| 문서 | 내용 |
|---|---|
| [docs/concepts.md](docs/concepts.md) | gang scheduling, Kueue/TAS 개념, Kueue의 한계, Kueue vs KAI 기능 점검표, 대안 스케줄러 |
| [docs/test-results.md](docs/test-results.md) | 테스트 환경과 Phase별 결과표 (Phase 0~4) |
| [docs/kueue-architecture.md](docs/kueue-architecture.md) | Kueue 아키텍처: 구성 요소, CRD, Job 처리 흐름, 스케줄링 사이클(쿼터·선점·Fair Sharing·TAS), 이 저장소 설정과 테스트 결과 |
| [docs/volcano-architecture.md](docs/volcano-architecture.md) | Volcano 아키텍처: 구성 요소, PodGroup·Queue, session·action·plugin, Pod 단위 evict가 생기는 이유 |
| [docs/kai-architecture.md](docs/kai-architecture.md) | KAI Scheduler 아키텍처: operator·scheduler·binder·pod-grouper, action·plugin, Queue quota·fair share 계산 |
| [docs/policy-support.md](docs/policy-support.md) | 고객 정책별 지원 여부(기본 기능 / alpha / 확장 필요)와 근거 테스트 |
| [docs/preemption-and-extension.md](docs/preemption-and-extension.md) | 기본 기능으로 안 되는 선점 정책, Kueue 확장 API로 만드는 방법 |
| [docs/cases-and-references.md](docs/cases-and-references.md) | LG U+ 사례, 솔루션별 도입 회사와 규모 |
| [docs/image-pull.md](docs/image-pull.md) | 대규모 학습 시작 시 컨테이너 이미지 다운로드 병목과 해결 방법 |
| [blog/eks-large-image-fast-start.md](blog/eks-large-image-fast-start.md) | 블로그: 10GB 학습 이미지 pull 가속 방법 17가지를 직접 재 본 결과([I1](docs/test-scenarios.md#i1), [I2](docs/test-scenarios.md#i2) 요약) |
| [docs/architecture.md](docs/architecture.md) | 스케줄러별 아키텍처 다이어그램(kube-scheduler, Kueue, Volcano, KAI, Kueue + Volcano): API 서버 admission과 watch, bind 경로 |
| [docs/custom-scheduling.md](docs/custom-scheduling.md) | 스케줄러별 기본 정책 비교표와 custom scheduling 구현 방법(operator 방식 [S11](docs/test-scenarios.md#s11)/V11/K11, plugin 방식 예제 코드) |
| [docs/gpu-capacity-check.md](docs/gpu-capacity-check.md) | GPU instance 용량을 간접적으로 확인하는 방법(명령어 포함): 제공 AZ, Service Quotas, Spot placement score, Capacity Blocks, Capacity Reservation |
| [docs/observability.md](docs/observability.md) | DCGM(NVIDIA Data Center GPU Manager), eBPF(extended Berkeley Packet Filter) 기반 GPU 관측 |
| [docs/glossary.md](docs/glossary.md) | 용어 설명 |
| [docs/test-plan.md](docs/test-plan.md) | 테스트 계획, 클러스터 구성, 비용 |
| [manifests/](manifests/), [scripts/](scripts/), [results/](results/) | 매니페스트, 실행 스크립트, 원본 로그 |
