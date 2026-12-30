# 테스트 계획

## 1. 클러스터 구성

Amazon EKS(Amazon Elastic Kubernetes Service) `k8s-gpu-sched`, Kubernetes 1.35, ap-northeast-2. 정의: [infra/cluster.yaml](../infra/cluster.yaml)

| 노드 그룹 | 인스턴스 | 대수 | 용도 |
|---|---|---|---|
| `system` | m5.xlarge | 2 | [Kueue](https://kueue.sigs.k8s.io/docs/overview/), [Volcano](https://volcano.sh/en/docs/), [KAI Scheduler](https://github.com/kai-scheduler/KAI-Scheduler), [KWOK(Kubernetes WithOut Kubelet)](https://kwok.sigs.k8s.io/) controller, Prometheus |
| `fake-gpu` | m5.xlarge | 8 | 노드마다 `nvidia.com/gpu: 8` patch (GPU(Graphics Processing Unit) 64장). block 2 × rack 2 × 노드 2 label |
| `gpu-l4` | g6.xlarge (L4 × 1) | 0 → 2 | [device plugin](https://github.com/NVIDIA/k8s-device-plugin), 실제 GPU 할당, 2노드 GPU gang, [time-slicing](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/gpu-sharing.html) |
| `gpu-a100` | p4d.24xlarge (A100 40GB × 8) | 0 → 1 | [MIG(Multi-Instance GPU)](https://docs.nvidia.com/datacenter/tesla/mig-user-guide/) |
| KWOK 가짜 노드 | 없음 | 192 | H100×8 128대(4 block × 8 rack) + A100×8 64대(2 block × 8 rack), rack당 노드 4대, GPU 1,536장 |

> [!NOTE]
> **가짜 GPU 노드**: 일반 CPU(Central Processing Unit) 노드의 `status.capacity`에 `nvidia.com/gpu`를 직접 넣은 노드입니다. 스케줄러는 숫자만 보기 때문에 쿼터, 선점, gang 동작을 확인할 수 있습니다. 실제 GPU 연산은 할 수 없습니다. 스크립트: [scripts/patch-fake-gpu.sh](../scripts/patch-fake-gpu.sh)

> [!NOTE]
> **KWOK**: 실제 서버 없이 가짜 Node와 Pod를 만드는 도구입니다. 컨테이너는 실행되지 않지만, 노드 수백 대 규모의 스케줄링을 EC2 비용 없이 테스트할 수 있습니다.

Kueue, Volcano, KAI Scheduler가 같은 노드의 자원을 두고 경쟁하지 않도록 단계별로 하나씩 켜고 테스트합니다.

## 2. 사용 버전 (각 프로젝트의 최신 stable release, 2026-12-29 기준)

| 프로젝트 | 버전 |
|---|---|
| Kueue | v0.21.2 |
| Volcano | v1.16.1 |
| KAI Scheduler | v0.22.0 |
| scheduler-plugins (Coscheduling) | v0.36.8 |
| KWOK | v0.8.0 |
| NVIDIA [GPU Operator](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/index.html) | v26.7.3 |
| NVIDIA device plugin | v0.20.2 |

## 3. 시나리오

테스트용 Job은 [scripts/gen-dist-job.sh](../scripts/gen-dist-job.sh)로 만듭니다. 각 Pod는 torchrun처럼 모든 peer가 뜰 때까지 기다린 뒤(rendezvous) 정해진 시간 동안 실행됩니다. 그래서 일부 Pod만 뜨면 Job이 진행되지 않는 분산 학습의 특성을 재현합니다.

> [!NOTE]
> 아래 표는 실행 전 계획입니다. 실제로 실행한 테스트(계획에 없던 [S5b](test-scenarios.md#s5b), [S5c](test-scenarios.md#s5c), [S6b](test-scenarios.md#s6b), [S7](test-scenarios.md#s7)~[S11](test-scenarios.md#s11), [K9](test-scenarios.md#k9), [V9](test-scenarios.md#v9), [K11](test-scenarios.md#k11), [V11](test-scenarios.md#v11), [KV1](test-scenarios.md#kv1)~[KV4](test-scenarios.md#kv4), [N1](test-scenarios.md#n1), [F1](test-scenarios.md#f1), [I1](test-scenarios.md#i1), [I2](test-scenarios.md#i2) 포함)의 부하, 절차, 측정 기준은 [test-scenarios.md](test-scenarios.md)에, 결과는 [test-results.md](test-results.md)에 있습니다.

### Phase 0. 기준선 (기본 kube-scheduler)
| ID | 시나리오 | 확인할 내용 |
|---|---|---|
| [S0](test-scenarios.md#s0) | GPU 64장 환경에 Pod 5개 × GPU 8 (40장) Job 2개 동시 제출. 실제로는 Pod 10개 × GPU 4 조건도 실행 | 두 Job이 GPU를 나눠 가진 채 멈추는 deadlock |

### Phase 1. Kueue (`fake-gpu` 노드)
| ID | 시나리오 | 확인할 내용 |
|---|---|---|
| [S1](test-scenarios.md#s1) | [ClusterQueue](https://kueue.sigs.k8s.io/docs/concepts/cluster_queue/)/LocalQueue 쿼터 | 쿼터를 넘는 Job이 대기하는지 |
| [S2](test-scenarios.md#s2) | [WorkloadPriorityClass](https://kueue.sigs.k8s.io/docs/concepts/workload_priority_class/), preemption | 높은 우선순위 Job이 낮은 우선순위 Job을 선점하는지 |
| [S3](test-scenarios.md#s3) | [Cohort](https://kueue.sigs.k8s.io/docs/concepts/cohort/) borrowing/lending, reclaim | 빌려 쓴 쿼터를 원래 주인이 회수하는지 |
| [S4](test-scenarios.md#s4) | [Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/fair_sharing/) | 경쟁 상황의 팀별 GPU 배분 비율 |
| [S5](test-scenarios.md#s5) | all-or-nothing, waitForPodsReady | [S0](test-scenarios.md#s0) deadlock이 해결되는지, timeout 후 requeue |
| [S6](test-scenarios.md#s6) | [TAS(Topology-Aware Scheduling)](https://kueue.sigs.k8s.io/docs/concepts/topology_aware_scheduling/) | rack/block `required`, `preferred` 배치 결과 |

### Phase 2. gang scheduler 비교 (`fake-gpu` 노드)
[S0](test-scenarios.md#s0), [S2](test-scenarios.md#s2), [S3](test-scenarios.md#s3), [S4](test-scenarios.md#s4), [S5](test-scenarios.md#s5)를 Volcano, KAI Scheduler로 실행하고(Coscheduling 플러그인은 큐가 없어서 [S0](test-scenarios.md#s0), [S5](test-scenarios.md#s5)만. **Coscheduling은 실제로 실행하지 않았습니다**) gang 보장, 선점 방식, 큐 계층, **팀별 할당량의 동적 조절**(빌려 쓰기, 회수, 공정 분배), 설정 복잡도를 비교합니다.

| 개념 | Kueue | Volcano | KAI Scheduler |
|---|---|---|---|
| 보장량 | ClusterQueue `nominalQuota` (`lendingLimit`) | Queue `guarantee` / `deserved` | Queue `quota` |
| 빌려 쓰기 한도 | `borrowingLimit` | Queue `capability` | Queue `limit`, `overQuotaWeight` |
| 회수 | `reclaimWithinCohort` | `reclaimable` + `reclaim` action | reclaim |
| 공정 분배 | Fair Sharing `weight` | proportion 플러그인 `weight` | fairness (`overQuotaWeight`) |
| 계층 | Cohort (계층 Cohort) | Queue `parent` | Queue `parentQueue` |

> [!NOTE]
> KAI Scheduler 필드 이름(`quota`, `limit`, `overQuotaWeight`, `parentQueue`)은 v0.22.0 설치 후 실제로 쓴 [manifests/kai/queues.yaml](../manifests/kai/queues.yaml)과 같습니다.

> [!NOTE]
> **Kueue DynamicQuotaOrchestrator (v1alpha1)**: CapacityProvider가 보고한 실제 용량(노드 추가·삭제, 오토스케일링 등)에 맞춰 Cohort/ClusterQueue의 effective quota를 자동으로 다시 나누는 alpha 기능입니다. Helm `enableAlphaAPIs: true`가 필요합니다. 팀 수요에 따른 배분이 아니라 "용량 변화에 따른 재배분"이라서 선택 항목으로 둡니다.

### Phase 3. 실제 GPU
| ID | 시나리오 | 노드 |
|---|---|---|
| [G1](test-scenarios.md#g1) | GPU Operator 설치, Pod에서 `nvidia-smi` | g6.xlarge |
| [G2](test-scenarios.md#g2) | Kueue `l4` flavor admission, 2노드 GPU gang Job | g6.xlarge × 2 |
| [G3](test-scenarios.md#g3) | time-slicing, KAI Scheduler GPU sharing | g6.xlarge |
| [G4](test-scenarios.md#g4) | MIG 분할과 MIG 자원 스케줄링 (**보류**: p4d 용량 부족, p5 Spot에서 시도 후 중단) | p4d.24xlarge |

> [!WARNING]
> p4d.24xlarge는 시간당 약 $30.41(ap-northeast-2 On-Demand)입니다. [G4](test-scenarios.md#g4)를 할 때만 켜고 끝나면 바로 0대로 줄입니다.

### Phase 4. 대규모 (KWOK)
| ID | 시나리오 | 측정 항목 |
|---|---|---|
| [L1](test-scenarios.md#l1) | 팀 16개, Workload(batch/v1 Job) 2,000개 일괄 제출 | admission 처리량, admit까지 걸린 시간 p50/p99 |
| [L2](test-scenarios.md#l2) | 우선순위가 섞인 상태에서 대량 선점 | 선점 횟수, 안정화 시간 |
| [L3](test-scenarios.md#l3) | Fair Sharing 장시간 실행 (**실행하지 않음**) | 팀별 GPU 사용량 분포 |
| [L4](test-scenarios.md#l4) | 대규모 TAS: `required: rack` Job 300개 (H100 4 block × 8 rack, A100 2 block × 8 rack, rack = GPU 32장) | 토폴로지 조건을 지킨 비율, 배치 지연 |
| [L5](test-scenarios.md#l5) | [L1](test-scenarios.md#l1)과 같은 Workload를 Kueue / Volcano / KAI Scheduler로 실행 ([L4](test-scenarios.md#l4)는 Kueue로만 실행) | 스케줄러별 처리량과 지연 |

### Phase 5. 정리
- 고객 정책 지원표: [policy-support.md](policy-support.md)
- README 갱신
- AWS 리소스 삭제(2026-12-29 17:16 UTC 완료): 클러스터 밖에서 만든 리소스(추가 subnet, VPC endpoint, private ECR)를 먼저 지운 뒤 `eksctl delete cluster --name k8s-gpu-sched --region ap-northeast-2 --disable-nodegroup-eviction`. 추가 subnet을 남겨 두면 eksctl의 VPC stack 삭제가 실패합니다.

## 4. 비용 (ap-northeast-2 On-Demand)

| 상태 | 시간당 |
|---|---|
| 기본 (컨트롤 플레인 + m5.xlarge 10대 + NAT(Network Address Translation) gateway) | 약 $2.6 |
| g6.xlarge 2대 추가 | 약 $4.6 |
| p4d.24xlarge 1대 추가 | 약 $33 |

테스트가 끝나면 `eksctl delete cluster -f infra/cluster.yaml`로 삭제합니다.
