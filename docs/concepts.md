# 스케줄링 개념과 솔루션별 기능

[← README](../README.md)

## 1. 스케줄링: Gang scheduling, Queue, 정책 기반 우선순위

### 요약
[Kueue](https://kueue.sigs.k8s.io/docs/overview/), [Volcano](https://volcano.sh/en/docs/), [KAI Scheduler](https://github.com/kai-scheduler/KAI-Scheduler) 같은 오픈소스로 **큐, 우선순위, gang scheduling의 기본 기능은 확보할 수 있습니다.** 다만 고객 고유의 정책(예: 사용량 기반 동적 우선순위, 데드라인/SLA 기반 정렬)은 기본 기능으로 표현되지 않아 확장이나 커스텀 개발이 필요할 수 있습니다. 정책별 지원 여부는 [docs/policy-support.md](policy-support.md)에 정리합니다(작성 중).

> [!NOTE]
> **Gang scheduling**: 분산 학습 Job의 Pod 전체를 **모두 배치할 수 있을 때만 한꺼번에** 배치하는 방식입니다. 기본 kube-scheduler는 Pod를 하나씩 배치하기 때문에, Job 두 개가 GPU(Graphics Processing Unit)를 나눠 가진 채 둘 다 시작하지 못하는 deadlock이 생길 수 있습니다.

### Kueue가 지원하는 것

> [!NOTE]
> **Kueue**: Kubernetes SIG(Special Interest Group) Scheduling의 Job 큐잉 컨트롤러입니다. Job을 **언제 실행할지(admission)** 를 쿼터와 우선순위로 정합니다. Pod를 노드에 배치하는 일은 kube-scheduler가 합니다.

| 기능 | Kueue 리소스/설정 | 내용 |
|---|---|---|
| 계층 큐 | [ClusterQueue](https://kueue.sigs.k8s.io/docs/concepts/cluster_queue/), LocalQueue | 클러스터 단위 쿼터(ClusterQueue)와 namespace/팀 단위 큐(LocalQueue) |
| 우선순위, 선점 | [WorkloadPriorityClass](https://kueue.sigs.k8s.io/docs/concepts/workload_priority_class/), `preemption` | 큐 안의 순서를 정하고, 우선순위가 높은 Workload가 낮은 Workload를 선점 |
| 쿼터 공유 | [Cohort](https://kueue.sigs.k8s.io/docs/concepts/cohort/), `borrowingLimit`, `lendingLimit` | 남는 쿼터를 빌려 주고 빌려 오기, 원래 주인이 필요하면 회수(reclaim) |
| 공정 분배 | [Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/fair_sharing/) | Cohort 안에서 ClusterQueue별 사용 비율을 `weight` 기준으로 조절 |
| gang에 가까운 동작 | all-or-nothing admission, [`waitForPodsReady`](https://kueue.sigs.k8s.io/docs/tasks/manage/setup_wait_for_pods_ready/) | Job 전체 쿼터를 한 번에 확보하고, Pod가 제한 시간 안에 모두 Ready가 되지 않으면 Job을 큐로 돌려보냄 |
| 토폴로지 배치 | Topology-Aware Scheduling ([TAS](https://kueue.sigs.k8s.io/docs/concepts/topology_aware_scheduling/)) | rack, block 같은 노드 토폴로지를 고려해 Pod를 모아 배치 |

> [!NOTE]
> **Cohort**: 서로 쿼터를 빌려 주고 빌려 올 수 있는 ClusterQueue 묶음입니다.

> [!NOTE]
> **waitForPodsReady**: Admission된 Job의 Pod가 `timeout` 안에 모두 Ready가 되지 않으면 Job을 다시 suspend하고 큐로 돌려보내는 Kueue 설정입니다.

> [!NOTE]
> **TAS (Topology-Aware Scheduling)**: 노드가 물리적으로 어디에 있는지(같은 rack, 같은 block 등)를 고려해 Pod를 배치하는 Kueue 기능입니다. 분산 학습은 GPU끼리 통신이 많아서, 같은 rack 안에 모여 있을수록 빠릅니다.
>
> ```
>           [ 데이터센터 ]
>          /              \
>    [block-0]          [block-1]        ← 스위치 묶음 (멀리 떨어짐)
>     /     \            /     \
> [rack-0][rack-1]  [rack-2][rack-3]     ← 같은 rack = 같은 스위치 아래
> ```
>
> - 관리자는 노드 label로 계층(block → rack → hostname)을 `Topology` 객체에 정의합니다. AWS(Amazon Web Services)에서는 EC2 instance topology가 주는 `topology.k8s.aws/network-node-layer-*` label을 쓸 수 있습니다.
> - 사용자는 Job에 **required**(반드시 같은 rack/block 안, 안 되면 대기) 또는 **preferred**(가능하면 같은 단위 안, 안 되면 가장 가까운 곳에 나눔)를 지정합니다.
> - Kueue가 admission 단계에서 **실제 노드별 남은 GPU**를 보고 자리를 계산합니다. 그래서 노드가 부족하면 admission 자체를 막아 주는 효과도 있습니다(테스트 [S5b](test-scenarios.md#s5b)).

> [!IMPORTANT]
> **Kueue가 보는 "남은 GPU"는 쿼터 숫자입니다.** TAS가 없으면 Kueue는 ClusterQueue의 `nominalQuota`에서 이미 admit한 양을 뺀 **숫자만 보고** admit합니다. 실제 노드에 빈 GPU가 있는지는 보지 않습니다. 그래서 노드 장애나 cordon, Kueue를 거치지 않은 Pod, **단편화**(노드 8대에 1장씩 비어 있는데 Pod 하나가 8장을 요구하는 경우) 때문에 쿼터와 실제 상태가 어긋나면 admit 후 Pod 일부만 뜹니다(테스트 [S5c](test-scenarios.md#s5c): 쿼터 64, 실제 56인데 64장 Job을 admit).
>
> TAS의 **목적은 위치**지만, 위치를 계산하려면 노드별 빈 GPU를 알아야 하므로 **부수 효과로 실제 용량을 확인**하게 됩니다(테스트 [S5b](test-scenarios.md#s5b)). 노드 계층이 따로 없어도 hostname 한 단계짜리 Topology로 이 효과를 얻을 수 있습니다.

### Kueue의 한계
- **Kueue는 admission 단계만 담당합니다.** Pod를 실제 노드에 배치하는 일은 kube-scheduler가 합니다. 그래서 Pod 단위의 엄격한 gang scheduling(co-scheduling)과는 다릅니다. 예외로 TAS를 쓰면 Kueue가 Pod에 scheduling gate와 nodeSelector를 넣어서 배치에도 관여합니다.
- **Kueue만으로 gang이 충분한가**는 구성에 따라 다릅니다.

  | 구성 | 평가 | 근거 |
  |---|---|---|
  | GPU 노드를 Kueue 전용으로 두고 TAS flavor + `waitForPodsReady` | 실무적으로 충분 | [S5a](test-scenarios.md#s5a)(deadlock 없음), [S5b](test-scenarios.md#s5b)(노드 부족 시 admission 거부) |
  | TAS 없이 쿼터만 사용 | 부족. 쿼터와 실제 노드가 어긋나면 timeout까지 GPU가 놀고 재시도를 반복 | [S5c](test-scenarios.md#s5c) |
  | Kueue를 거치지 않는 Pod가 같은 GPU 노드를 사용 | 부족. admission과 bind 사이에 다른 Pod가 자리를 차지해 gang이 깨짐(3회 중 3회). [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/)로 Kueue 밖 GPU Pod를 막으면 해결 | [S7](test-scenarios.md#s7), [S7b](test-scenarios.md#s7b) |
  | MPI(Message Passing Interface)처럼 모든 Pod의 동시 bind가 꼭 필요한 작업 | Pod 단위 gang(Volcano, KAI, Coscheduling)이 더 확실 | [V5](test-scenarios.md#v5), [K5](test-scenarios.md#k5) |
- Pod 단위 gang scheduling이 필요하면 아래 대안이 있습니다.
- 사용량에 따라 우선순위를 동적으로 바꾸거나, 데드라인/SLA로 정렬하는 등 고객 고유의 비즈니스 규칙은 기본 기능만으로 표현하기 어려울 수 있습니다.

### 단독으로 쓸 때: 대규모 GPU 클러스터 활용률에 필요한 기능 점검 (Kueue vs KAI Scheduler)

표시: ✅ 테스트로 확인, ⚠️ 동작하지만 한계 있음, ❌ 안 됨, 🧪 alpha 또는 테스트 예정, ➖ 기능은 있으나 이 저장소에서 미검증. 테스트 ID는 [5. 테스트 결과](test-results.md#5-테스트-결과) 참고.

| 분류 | 필요한 기능 | Kueue v0.21.2 단독 | 근거 | KAI Scheduler v0.22.0 단독 | 근거 |
|---|---|---|---|---|---|
| 쿼터 | 팀별 보장량 | ✅ ClusterQueue `nominalQuota` | [S1](test-scenarios.md#s1) | ✅ Queue `quota` | [K0](test-scenarios.md#k0) |
| | 팀별 상한 | ✅ `borrowingLimit` (➖ 미검증) | - | ✅ Queue `limit` | [K0](test-scenarios.md#k0) (`OverLimit`) |
| | 조직/팀 계층 | ➖ 계층형 Cohort | - | ➖ Queue `parentQueue` (구성만 사용) | [K0](test-scenarios.md#k0)~[K5](test-scenarios.md#k5) |
| 빌려주기 | 남는 GPU를 다른 팀이 사용 | ✅ Cohort borrowing | [S3](test-scenarios.md#s3) (A가 64장 사용) | ✅ over-quota | [K3](test-scenarios.md#k3), [K4](test-scenarios.md#k4) |
| | 빌려준 GPU 회수 | ✅ `reclaimWithinCohort` | [S3](test-scenarios.md#s3) (64→48) | ✅ reclaim | [K3](test-scenarios.md#k3) (64→48) |
| | 빌려 줄 양 제한 | ➖ `lendingLimit` | - | ⚠️ 별도 필드 없음, `limit`로 간접 제어 | - |
| 공정 분배 | 남는 GPU를 비율대로 나눔 | ✅ Fair Sharing `weight` | [S4](test-scenarios.md#s4) (8/8) | ✅ `overQuotaWeight` | [K4](test-scenarios.md#k4) (8/8, 유휴 없음) |
| | 과거 사용량 반영 | ➖ Admission Fair Sharing | - | ➖ time-based fairshare | - |
| 우선순위 | 팀 내 우선순위 선점 | ✅ WorkloadPriorityClass + `withinClusterQueue` | [S2](test-scenarios.md#s2) | ✅ PriorityClass | [K2](test-scenarios.md#k2) (gang 전체 evict) |
| | 다른 팀의 낮은 우선순위 선점 | ⚠️ 빌려 쓰는 중일 때만 (`borrowWithinCohort`, `maxPriorityThreshold`) | 설정만 | ⚠️ reclaim과 queue 우선순위로 일부 | - |
| | 실행 중 우선순위 변경 | ✅ Job label 변경 | [S9](test-scenarios.md#s9) | ❌ 확인된 방법 없음 | - |
| | 선점 금지 대상 | ⚠️ 우선순위로만 구분 | - | ✅ PriorityClass 100 이상은 선점 불가 | 문서 |
| 선점 제어 | 최소 실행 시간 보장 | ✅ alpha [PreemptionConfig](https://github.com/kubernetes-sigs/kueue/tree/main/keps/13396-configurable-preemptions) `timeConstraints.execution` | [S10a](test-scenarios.md#s10a) | ✅ [`preemptMinRuntime`](https://github.com/kai-scheduler/KAI-Scheduler/tree/main/docs/queues), `reclaimMinRuntime` | ➖ |
| | 선점 빈도 제한 | ✅ alpha [PreemptionLimit](https://github.com/kubernetes-sigs/kueue/tree/main/keps/16925-preemption-limits) | [S10b](test-scenarios.md#s10b) | ❌ | - |
| gang | all-or-nothing | ✅ Job 단위 admission (Pod는 kube-scheduler가 bind) | [S5a](test-scenarios.md#s5a) | ✅ Pod 단위 gang ([PodGroup](https://volcano.sh/en/docs/podgroup/) minMember) | [K5](test-scenarios.md#k5) |
| | 노드가 모자랄 때 | ✅ TAS flavor는 admission 거부. TAS가 없으면 ⚠️ timeout까지 GPU 유휴 | [S5b](test-scenarios.md#s5b), [S5c](test-scenarios.md#s5c) | ✅ bind하지 않음 | [K5](test-scenarios.md#k5) |
| | 다른 스케줄러 Pod와 경합 | ❌ gang이 깨짐. ValidatingAdmissionPolicy로 막아야 함 | [S7](test-scenarios.md#s7), [S7b](test-scenarios.md#s7b) | ➖ 자체 스케줄러지만 default-scheduler Pod와 같은 노드를 쓰면 경합 가능 | - |
| 토폴로지 | rack/block 단위 배치 | ✅ TAS required / preferred | [S6](test-scenarios.md#s6), [S6b](test-scenarios.md#s6b) | ➖ Topology 지원 | - |
| | 노드 장애 후 재배치 | ✅ TAS `NodeFailures`로 전체 evict 후 재admission | [S8](test-scenarios.md#s8) | ➖ | - |
| 활용률 | 작은 Job으로 빈자리 채우기 | ⚠️ `BestEffortFIFO`로 뒤 Job admission. 큰 Job 자리 예약은 없어서 큰 Job이 계속 밀릴 수 있음 | [S1](test-scenarios.md#s1) | ⚠️ backfill. 큰 Job 보호 방식은 미검증 | - |
| | 단편화 해소 (Pod 재배치) | ❌ | - | ➖ consolidation | - |
| | GPU 나눠 쓰기 | ⚠️ [MIG(Multi-Instance GPU)](https://docs.nvidia.com/datacenter/tesla/mig-user-guide/) 프로파일을 resource로 쿼터만 관리. 분할은 [GPU Operator](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/index.html)가 함 | [G3](test-scenarios.md#g3) ([G4](test-scenarios.md#g4) MIG는 용량 부족으로 미검증) | ✅ [`gpu-fraction`](https://github.com/kai-scheduler/KAI-Scheduler/tree/main/docs/gpu-sharing) | [G3](test-scenarios.md#g3) ([L4](test-scenarios.md#l4) 1장에 0.5 × 2) |
| | 여러 GPU 종류 (H100/A100) | ➖ ResourceFlavor + `flavorFungibility` | Phase 4 | ➖ nodeSelector, Queue별 resource | - |
| 확장 | 오토스케일 연동 | ➖ ProvisioningRequest (Cluster Autoscaler) | - | ➖ Pending Pod로 Karpenter/CA 동작 | - |
| | 멀티 클러스터 | ➖ [MultiKueue](https://kueue.sigs.k8s.io/docs/concepts/multikueue/) | - | ❌ | - |
| | 대규모 처리량 | ✅ | [L1](test-scenarios.md#l1), [L2](test-scenarios.md#l2), [L5](test-scenarios.md#l5) ([KWOK(Kubernetes WithOut Kubelet)](https://kwok.sigs.k8s.io/) 192노드, GPU 1,536장, Job 2,000개 10분 안에 99%). `blockAdmission`은 꺼야 함 | ⚠️ | [L5](test-scenarios.md#l5) (binder resource를 올려야 함, 96%) |

> [!IMPORTANT]
> **요약**
> - **Kueue 단독**: 쿼터, 빌려주기와 회수, Fair Sharing, 우선순위 선점, TAS, 노드 장애 대응은 **설정만으로 동작함을 확인**했습니다([S1](test-scenarios.md#s1)~[S8](test-scenarios.md#s8)). 다만 두 가지를 같이 해야 합니다. GPU flavor에 TAS를 켜고, ValidatingAdmissionPolicy로 Kueue를 거치지 않는 GPU Pod를 막아야 합니다. 남는 약점은 다음과 같습니다.
>   - 선점 보호(최소 실행 시간 보장, 선점 빈도 제한)는 alpha 기능으로 동작을 확인했습니다([S10](test-scenarios.md#s10)). 다만 API(Application Programming Interface)가 바뀔 수 있습니다.
>   - 큰 Job의 자리를 예약하지 않아 큰 Job이 계속 밀릴 수 있습니다.
>   - GPU 분할을 직접 하지 않습니다.
> - **KAI 단독**: 쿼터, 빌려주기와 회수, 공정 분배, Pod 단위 gang, GPU 분할(fractional)을 확인했습니다([K0](test-scenarios.md#k0)~[K5](test-scenarios.md#k5), [G3](test-scenarios.md#g3)). Kueue에 없는 **최소 실행 시간 보장**과 **선점 불가 PriorityClass**를 기본으로 제공합니다. 하지만 다음은 제공하지 않습니다.
>   - 실행 중 우선순위 변경
>   - 선점 빈도 제한
>   - 멀티 클러스터
>
>   토폴로지 기능은 이 저장소에서 아직 검증하지 않았습니다.
> - "대규모"에서의 처리량과 지연은 Phase 4(KWOK)에서 두 스케줄러를 같은 부하로 비교합니다.

### 대안 스케줄러

| | Kueue | Volcano | KAI Scheduler | Coscheduling 플러그인 |
|---|---|---|---|---|
| 형태 | admission 컨트롤러 (kube-scheduler와 함께 사용) | 별도 스케줄러 | 별도 스케줄러 | kube-scheduler 플러그인 |
| 관리 주체 | Kubernetes SIG Scheduling | CNCF(Cloud Native Computing Foundation) | NVIDIA (Run:ai 스케줄러를 오픈소스화) | Kubernetes SIG Scheduling (scheduler-plugins) |
| Pod 단위 gang | ✗ (`waitForPodsReady`로 보완) | ✓ PodGroup `minMember` | ✓ PodGroup | ✓ PodGroup `minMember` |
| 큐/쿼터 | ✓ 계층 큐, Cohort | ✓ Queue (계층 큐) | ✓ 계층 큐, over-quota | ✗ |
| 테스트 버전 | v0.21.2 | v1.16.1 | v0.22.0 | v0.36.8 |

> [!IMPORTANT]
> **Kubernetes 본체에도 gang scheduling이 들어오고 있습니다.** Kubernetes v1.35에서 Workload API와 GangScheduling이 alpha로 들어왔고([v1.35 블로그](https://kubernetes.io/blog/2025/12/29/kubernetes-v1-35-introducing-workload-aware-scheduling/)), v1.38에서 Workload-Aware Scheduling core가 beta가 되었습니다([v1.38 블로그](https://kubernetes.io/blog/2026/12/17/kubernetes-v1-38-workload-aware-scheduling/)). Coscheduling 플러그인이 하던 역할이 kube-scheduler로 흡수되는 흐름입니다. 이 테스트는 EKS(Amazon Elastic Kubernetes Service) 1.35에서 했고, EKS는 alpha 기능을 켜지 않으므로 네이티브 gang scheduling은 테스트 범위에서 뺐습니다.

각 항목은 테스트로 확인한 뒤 [results/](../results/)의 결과에 맞춰 갱신합니다.
