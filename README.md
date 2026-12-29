# k8s-gpu-scheduling

Kubernetes에서 GPU 작업을 스케줄링하는 오픈소스(Kueue, Volcano, KAI Scheduler, Coscheduling 플러그인)를 비교하고, Amazon EKS에서 직접 테스트한 결과를 정리한 저장소입니다.

- 용어 설명: [docs/glossary.md](docs/glossary.md)
- 테스트 계획: [docs/test-plan.md](docs/test-plan.md)
- 테스트 결과: [5. 테스트 결과](#5-테스트-결과) (진행 중, 원본 로그는 [results/](results/))
- 레퍼런스: [6. 솔루션별 레퍼런스](#6-솔루션별-레퍼런스)

---

## 1. 스케줄링: Gang scheduling, Queue, 정책 기반 우선순위

### 요약
Kueue, Volcano, KAI Scheduler 같은 오픈소스로 **큐, 우선순위, gang scheduling의 기본 기능은 확보할 수 있습니다.** 다만 고객 고유의 정책(예: 사용량 기반 동적 우선순위, 데드라인/SLA 기반 정렬)은 기본 기능으로 표현되지 않아 확장이나 커스텀 개발이 필요할 수 있습니다. 정책별 지원 여부는 [docs/policy-support.md](docs/policy-support.md)에 정리합니다(작성 중).

> [!NOTE]
> **Gang scheduling**: 분산 학습 Job의 Pod 전체를 **모두 배치할 수 있을 때만 한꺼번에** 배치하는 방식입니다. 기본 kube-scheduler는 Pod를 하나씩 배치하기 때문에, Job 두 개가 GPU를 나눠 가진 채 둘 다 시작하지 못하는 deadlock이 생길 수 있습니다.

### Kueue가 지원하는 것

> [!NOTE]
> **Kueue**: Kubernetes SIG Scheduling의 Job 큐잉 컨트롤러입니다. Job을 **언제 실행할지(admission)** 를 쿼터와 우선순위로 정합니다. Pod를 노드에 배치하는 일은 kube-scheduler가 합니다.

| 기능 | Kueue 리소스/설정 | 내용 |
|---|---|---|
| 계층 큐 | ClusterQueue, LocalQueue | 클러스터 단위 쿼터(ClusterQueue)와 namespace/팀 단위 큐(LocalQueue) |
| 우선순위, 선점 | WorkloadPriorityClass, `preemption` | 큐 안의 순서를 정하고, 우선순위가 높은 Workload가 낮은 Workload를 선점 |
| 쿼터 공유 | Cohort, `borrowingLimit`, `lendingLimit` | 남는 쿼터를 빌려 주고 빌려 오기, 원래 주인이 필요하면 회수(reclaim) |
| 공정 분배 | Fair Sharing | Cohort 안에서 ClusterQueue별 사용 비율을 `weight` 기준으로 조절 |
| gang에 가까운 동작 | all-or-nothing admission, `waitForPodsReady` | Job 전체 쿼터를 한 번에 확보하고, Pod가 제한 시간 안에 모두 Ready가 되지 않으면 Job을 큐로 돌려보냄 |
| 토폴로지 배치 | Topology-Aware Scheduling (TAS) | rack, block 같은 노드 토폴로지를 고려해 Pod를 모아 배치 |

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
> - 관리자는 노드 label로 계층(block → rack → hostname)을 `Topology` 객체에 정의합니다. AWS에서는 EC2 instance topology가 주는 `topology.k8s.aws/network-node-layer-*` label을 쓸 수 있습니다.
> - 사용자는 Job에 **required**(반드시 같은 rack/block 안, 안 되면 대기) 또는 **preferred**(가능하면 같은 단위 안, 안 되면 가장 가까운 곳에 나눔)를 지정합니다.
> - Kueue가 admission 단계에서 **실제 노드별 남은 GPU**를 보고 자리를 계산합니다. 그래서 노드가 부족하면 admission 자체를 막아 주는 효과도 있습니다(테스트 S5b).

> [!IMPORTANT]
> **Kueue가 보는 "남은 GPU"는 쿼터 숫자입니다.** TAS가 없으면 Kueue는 ClusterQueue의 `nominalQuota`에서 이미 admit한 양을 뺀 **숫자만 보고** admit합니다. 실제 노드에 빈 GPU가 있는지는 보지 않습니다. 그래서 노드 장애나 cordon, Kueue를 거치지 않은 Pod, **단편화**(노드 8대에 1장씩 비어 있는데 Pod 하나가 8장을 요구하는 경우) 때문에 쿼터와 실제 상태가 어긋나면 admit 후 Pod 일부만 뜹니다(테스트 S5c: 쿼터 64, 실제 56인데 64장 Job을 admit).
>
> TAS의 **목적은 위치**지만, 위치를 계산하려면 노드별 빈 GPU를 알아야 하므로 **부수 효과로 실제 용량을 확인**하게 됩니다(테스트 S5b). 노드 계층이 따로 없어도 hostname 한 단계짜리 Topology로 이 효과를 얻을 수 있습니다.

### Kueue의 한계
- **Kueue는 admission 단계만 담당합니다.** Pod를 실제 노드에 배치하는 일은 kube-scheduler가 합니다. 그래서 Pod 단위의 엄격한 gang scheduling(co-scheduling)과는 다릅니다. 예외로 TAS를 쓰면 Kueue가 Pod에 scheduling gate와 nodeSelector를 넣어서 배치에도 관여합니다.
- **Kueue만으로 gang이 충분한가**는 구성에 따라 다릅니다.

  | 구성 | 평가 | 근거 |
  |---|---|---|
  | GPU 노드를 Kueue 전용으로 두고 TAS flavor + `waitForPodsReady` | 실무적으로 충분 | S5a(deadlock 없음), S5b(노드 부족 시 admission 거부) |
  | TAS 없이 쿼터만 사용 | 부족. 쿼터와 실제 노드가 어긋나면 timeout까지 GPU가 놀고 재시도를 반복 | S5c |
  | Kueue를 거치지 않는 Pod가 같은 GPU 노드를 사용 | 부족. admission과 bind 사이에 다른 Pod가 자리를 차지해 gang이 깨짐(3회 중 3회). ValidatingAdmissionPolicy로 Kueue 밖 GPU Pod를 막으면 해결 | S7, S7b |
  | MPI처럼 모든 Pod의 동시 bind가 꼭 필요한 작업 | Pod 단위 gang(Volcano, KAI, Coscheduling)이 더 확실 | V5, K5 |
- Pod 단위 gang scheduling이 필요하면 아래 대안이 있습니다.
- 사용량에 따라 우선순위를 동적으로 바꾸거나, 데드라인/SLA로 정렬하는 등 고객 고유의 비즈니스 규칙은 기본 기능만으로 표현하기 어려울 수 있습니다.

### 대안 스케줄러

| | Kueue | Volcano | KAI Scheduler | Coscheduling 플러그인 |
|---|---|---|---|---|
| 형태 | admission 컨트롤러 (kube-scheduler와 함께 사용) | 별도 스케줄러 | 별도 스케줄러 | kube-scheduler 플러그인 |
| 관리 주체 | Kubernetes SIG Scheduling | CNCF | NVIDIA (Run:ai 스케줄러를 오픈소스화) | Kubernetes SIG Scheduling (scheduler-plugins) |
| Pod 단위 gang | ✗ (`waitForPodsReady`로 보완) | ✓ PodGroup `minMember` | ✓ PodGroup | ✓ PodGroup `minMember` |
| 큐/쿼터 | ✓ 계층 큐, Cohort | ✓ Queue (계층 큐) | ✓ 계층 큐, over-quota | ✗ |
| 테스트 버전 | v0.21.2 | v1.16.1 | v0.22.0 | v0.36.8 |

> [!IMPORTANT]
> **Kubernetes 본체에도 gang scheduling이 들어오고 있습니다.** Kubernetes v1.35에서 Workload API와 GangScheduling이 alpha로 들어왔고([v1.35 블로그](https://kubernetes.io/blog/2025/12/29/kubernetes-v1-35-introducing-workload-aware-scheduling/)), v1.38에서 Workload-Aware Scheduling core가 beta가 되었습니다([v1.38 블로그](https://kubernetes.io/blog/2026/12/17/kubernetes-v1-38-workload-aware-scheduling/)). Coscheduling 플러그인이 하던 역할이 kube-scheduler로 흡수되는 흐름입니다. 이 테스트는 EKS 1.35에서 했고, EKS는 alpha 기능을 켜지 않으므로 네이티브 gang scheduling은 테스트 범위에서 뺐습니다.

각 항목은 테스트로 확인한 뒤 [results/](results/)의 결과에 맞춰 갱신합니다.

---

## 2. 관측성 (Observability)

GPU 클러스터에서는 스케줄링과 별도로 GPU 사용률, 유휴 GPU, 작업별 GPU 메모리 사용량을 관측해야 합니다.

| 방법 | 내용 | 출처 |
|---|---|---|
| NVIDIA DCGM Exporter | GPU 사용률, 메모리, 온도 등을 Prometheus 메트릭으로 노출. GPU Operator에 포함 | https://github.com/NVIDIA/dcgm-exporter |
| Parca Agent | eBPF 기반 연속 프로파일러. CPU뿐 아니라 GPU 프로파일(커널 실행 시간, CUDA blocking 시간)도 지원 | https://github.com/parca-dev/parca-agent |
| AKS GPU profiling (Preview) | Inspektor Gadget(eBPF) + NVML + Pyroscope로 CUDA 메모리 할당 추적 | https://learn.microsoft.com/en-us/azure/aks/gpu-profiling |

> [!NOTE]
> **eBPF**: 커널을 고치지 않고 커널 안에서 작은 프로그램을 안전하게 실행하는 Linux 기술입니다. 이름은 패킷 필터(Berkeley Packet Filter)에서 왔지만, 지금은 네트워크뿐 아니라 CPU 스케줄러, 시스템 콜, 커널 함수(kprobe), 사용자 프로그램 함수(uprobe), CPU 타이머(perf event)에도 붙일 수 있는 범용 장치입니다. 애플리케이션을 고치지 않고 관측할 수 있어서 프로파일링과 모니터링에 많이 씁니다.

> [!NOTE]
> **eBPF로 CPU와 GPU를 관측하는 방법**
> - **참고**: 가장 널리 알려진 eBPF 도구는 Cilium(CNI, NetworkPolicy)과 Hubble(네트워크 관측)입니다. 이 도구들은 eBPF를 **네트워크 hook**에 붙인 것이고, 같은 기술을 다른 hook에 붙이면 보안(Tetragon, Falco), CPU 프로파일링(Parca, Pyroscope), 애플리케이션 추적(Pixie, Inspektor Gadget)이 됩니다.
> - **CPU**: perf event로 1초에 수십~수백 번 실행 중인 함수의 stack trace를 모아 flame graph를 만듭니다(Parca, Pyroscope). `sched_switch` tracepoint로 CPU 대기 시간도 잽니다.
> - **GPU**: eBPF는 CPU 쪽 커널에서 돌기 때문에 **GPU 칩 내부는 직접 보지 못합니다.** 대신 uprobe를 CUDA 라이브러리(`cudaLaunchKernel`, `cudaMalloc`, `cudaMemcpy` 등)에 붙여서 **어떤 프로세스가 GPU를 어떻게 부르고 얼마나 기다리는지** 추적합니다. GPU 사용률, 메모리, 온도 같은 지표는 eBPF가 아니라 **NVML/DCGM**에서 가져옵니다. 보통 이 둘을 Pod/프로세스 단위로 합쳐서 보여 줍니다(예: AKS GPU profiling = Inspektor Gadget(eBPF) + NVML).

> [!WARNING]
> **토스 eBPF 기반 CPU/GPU 관측 사례**: 내부 메모로 전달받은 내용이지만 **공개 출처를 확인하지 못했습니다.** toss.tech, SLASH, KubeCon 발표에서 해당 내용을 찾지 못했습니다. 공개 자료로 확인된 것은 [toss/kubectl-flame](https://github.com/toss/kubectl-flame)(yahoo/kubectl-flame 포크, Go 프로파일링에 eBPF 사용, GPU 기능 없음)뿐입니다. 출처를 확인하기 전에는 외부 자료에 인용하지 않는 것이 좋습니다.

---

## 3. 참고 사례

### LG U+: EKS Hybrid Nodes로 온프레미스 GPU 통합
- **행사**: AWS "2026 Modern Agentic Application Day" (2026-04-10)
- **발표**: LG U+ MLOps개발팀
- **내용**:
  - 온프레미스 AI 개발 환경을 Amazon EKS 기반 하이브리드로 전환했습니다. control plane은 EKS가 관리하고, 온프레미스 GPU 서버는 EKS Hybrid Nodes로 클러스터에 붙였습니다.
  - GPU를 하드웨어 단위로 고정 할당하던 방식을 수요 기반 동적 할당으로 바꿔 유휴 GPU를 줄였습니다.
- **출처**: https://www.thelec.net/news/articleView.html?idxno=6494

> [!TIP]
> **"고정 할당 → 수요 기반 동적 할당"의 뜻**: 고정 할당은 GPU 서버를 팀에 통째로 묶어 두는 방식이라, 그 팀이 쓰지 않는 동안 GPU가 놀게 됩니다. 동적 할당은 GPU를 하나의 풀로 모아 작업이 들어올 때마다 나눠 주는 방식입니다. 기사에는 구현 방법이 나오지 않지만, Kubernetes에서는 Kueue의 ClusterQueue 쿼터(팀별 보장량), Cohort borrowing(남는 GPU 빌려 쓰기), reclaim(돌려받기), Fair Sharing으로 같은 구조를 만들 수 있습니다. 이 저장소의 S1, S3, S4 테스트가 이 구조를 검증합니다.

> [!NOTE]
> **EKS Hybrid Nodes**: 온프레미스나 다른 환경의 서버를 Amazon EKS 클러스터의 노드로 등록하는 기능입니다. control plane은 AWS가 관리하고 노드는 고객 데이터센터에 둡니다.

> [!WARNING]
> 내부 메모에 있던 "수천 명 규모 멀티테넌트용 커스텀 스케줄러와 TGI를 직접 만들어 KubeCon에서 데모"라는 내용은 **공개 출처를 확인하지 못했습니다.** 위 AWS 행사 발표에는 스케줄러 구현 방식, 멀티테넌트 규모, TGI(Hugging Face Text Generation Inference)가 나오지 않습니다.

---

## 4. 테스트 환경

- Amazon EKS 1.35, ap-northeast-2. 클러스터 정의: [infra/cluster.yaml](infra/cluster.yaml)
- 가짜 GPU 노드(m5.xlarge에 `nvidia.com/gpu` extended resource를 patch), 실제 GPU 노드(g6.xlarge L4, p4d.24xlarge A100), KWOK 가짜 노드(대규모 테스트)
- 자세한 내용: [docs/test-plan.md](docs/test-plan.md)

---

## 5. 테스트 결과

> [!NOTE]
> 판정 기호: ✅ 기대대로 동작 / ⚠️ 동작하지만 주의할 점 있음 / ❌ 기대와 다름. 테스트 환경은 [4. 테스트 환경](#4-테스트-환경)과 같고, 가짜 GPU 노드 8대 × 8 = GPU 64장입니다.

### Phase 0. 기준선: 기본 kube-scheduler만 사용

분산 학습처럼 **모든 Pod가 모여야(rendezvous) 시작하는** Job 2개를 동시에 제출했습니다. 두 Job을 합친 요청(80장)이 클러스터(64장)보다 큽니다.

| 조건 | 시행 | deadlock | partial | clean | 결과 |
|---|---|---|---|---|---|
| Job당 Pod 5개 × GPU 8 | 5회 | 0 | 5 | 0 | ⚠️ 매번 한 Job은 실행되지만, 다른 Job이 Pod 3개로 **GPU 24장(37.5%)을 붙잡고 놂** |
| Job당 Pod 10개 × GPU 4 | 5회 | **2** | 3 | 0 | ❌ 5번 중 2번은 **GPU 64장을 모두 붙잡고 두 Job 모두 시작하지 못함**(Pod 9개/7개) |

> [!NOTE]
> **deadlock**: 두 Job 모두 Pod를 일부만 받아서 서로 상대가 GPU를 놓기를 기다리는 상태입니다. **partial**: 한 Job은 실행되지만 다른 Job이 GPU를 일부 붙잡고 기다리는 상태입니다. **clean**: 낭비 없이 한 Job만 실행되는 상태입니다.

Pod 수가 많을수록 Job controller가 Pod를 묶음 단위로 만들면서 두 Job의 Pod가 섞이고, 그래서 deadlock이 잘 생깁니다. 기본 kube-scheduler만으로는 분산 학습 Job의 GPU 낭비와 deadlock을 막을 수 없습니다. 근거: [results/phase0/](results/phase0/)

### Phase 1. Kueue v0.21.2

큐 구성: ClusterQueue 3개(team-a 32, team-b 16, team-c 16)를 cohort `gpu-pool`로 묶음. 선점 정책은 `withinClusterQueue: LowerPriority`, `reclaimWithinCohort: Any`. 매니페스트: [manifests/kueue/](manifests/kueue/)

| ID | 시나리오 | 기대 결과 | 실제 결과 | 판정 |
|---|---|---|---|---|
| S1 | 세 팀이 동시에 쿼터의 2배를 제출 | 팀별로 쿼터만큼만 실행 | A 32 / B 16 / C 16만 Admitted, 나머지는 `WaitingForQuota` | ✅ [로그](results/phase1/s1-quota.md) |
| S2 | 같은 큐에서 low로 쿼터를 채운 뒤 high 제출 | low 하나가 선점되고 high 실행 | `job-a-low-1`이 `Preempted: InClusterQueue`, high Admitted. 다른 팀은 영향 없음 | ✅ [로그](results/phase1/s2-priority-preemption.md) |
| S3 | A가 B, C의 빈 쿼터를 빌려 64장 사용 → B가 제출 | B 몫을 A에게서 회수 | A가 GPU 32장을 빌려 씀 → B 제출 후 A의 Job 하나가 `Preempted: InCohortReclamation`, B Admitted | ✅ [로그](results/phase1/s3-borrow-reclaim.md) |
| S4 | C가 비운 16장을 A, B가 경쟁. A가 30초 먼저 대량 제출 | 먼저 온 A가 독차지하지 않고 공정하게 나눔 | 빌린 16장이 **A 8 / B 8**로 나뉨. 그 과정에서 A의 Job 하나가 `Preempted: InCohortFairSharing`. A가 끝난 뒤에는 B가 남는 GPU를 모두 사용(48장) | ✅ [로그](results/phase1/s4-fair-sharing.md) |
| S5a | Phase 0과 같은 Job 2개(Pod 5 × GPU 8)를 Kueue로 제출 | deadlock 없이 하나씩 실행 | 하나는 Admitted(Pod 5개 모두 Running), 하나는 Pending. **GPU를 붙잡고 노는 Pod 없음** | ✅ [로그](results/phase1/s5-gang.md) |
| S5b | 노드 1대 cordon(실제 GPU 56, 쿼터 64) 후 64장 Job 제출. TAS flavor | waitForPodsReady로 evict 후 재대기 | **TAS가 실제 노드 용량을 보고 admission 자체를 거부**("fit only 7 out of 8 pod(s)"). Pod를 만들지 않아 GPU 낭비 없음 | ✅ (기대보다 좋음) [로그](results/phase1/s5-gang.md) |
| S5c | S5b와 같은 상황, TAS 없는 flavor | waitForPodsReady로 evict 후 재대기 | Admitted → Pod 7개 Running, 1개 Pending → 2분 뒤 `EvictedDueToPodsReadyTimeout` → Pod 삭제 후 다시 admit(requeue count=1) | ⚠️ 동작하지만 timeout까지 **GPU 56장이 놀고**, 노드가 복구되지 않으면 계속 반복 [로그](results/phase1/s5c-wait-for-pods-ready.md) |
| S6 | TAS required=rack / block | 같은 rack / block에만 배치, 안 들어가면 Pending | Pod 2개 → 같은 rack. Pod 4개 → 같은 block. rack에 안 들어가는 Pod 3개 → `TopologyPlacementFailed`로 Pending | ✅ [로그](results/phase1/s6-tas.md) |
| S6b | TAS preferred=rack, rack 하나를 넘는 Job | 가까운 곳에 최소한으로 나눠 배치 | Pod 3개 → block-0 안 rack 2개. Pod 5개 → block-1 전체 + 1개 | ✅ [로그](results/phase1/s6b-tas-preferred.md) |
| S7 | GPU 64장이 빈 상태에서 Kueue Job(Pod 8 × GPU 8)을 제출하고 바로 Kueue 밖 일반 Pod(GPU 8) 생성. TAS flavor | Kueue Job이 깨지지 않음 | 3회 모두 **일반 Pod가 노드 하나를 차지해 Kueue Job은 Pod 7개 Running, 1개 Pending**. TAS는 admission 시점의 노드 상태만 봄 | ❌ [로그](results/phase1/s7-race-non-kueue-pod.md) |
| S7b | S7 + ValidatingAdmissionPolicy (`kueue.x-k8s.io/cluster-queue-name` label이 없는 GPU Pod 거부) | 일반 Pod 거부, Kueue Pod는 정상 | 일반 Pod는 `denied request`로 생성 실패. Kueue Job Pod 8개 모두 Running(label `cq-team-a`) | ✅ [로그](results/phase1/s7b-deny-non-kueue-gpu-pod.md) [정책](manifests/kueue/04-deny-gpu-without-queue.yaml) |
| S8 | Pod 8 × GPU 8 Job 실행 중 노드 1대 drain(대체 자리 없음) → 90초 뒤 uncordon | Workload 전체 evict 후 노드 복구 시 재실행 | drain 30초 안에 `Evicted: NodeFailures`로 **Workload 전체 evict**(남은 Pod 7개도 정리). 노드가 모자란 동안 `TopologyPlacementFailed`로 재admission 보류. uncordon 후 다시 Admitted, 64장 사용 | ✅ [로그](results/phase1/s8-node-failure.md) |

**Phase 1 정리**
- Kueue는 쿼터, 우선순위 선점, cohort 빌려 쓰기와 회수, Fair Sharing을 **설정만으로** 기대대로 처리했습니다.
- **deadlock을 막는 방식은 "Job 단위 admission"입니다.** Job 전체 쿼터가 확보될 때만 Pod를 만들기 때문에 Phase 0의 deadlock과 partial이 생기지 않았습니다.
- **Kueue를 거치지 않는 GPU Pod는 gang을 깹니다(S7).** Kueue가 admission한 뒤 kube-scheduler가 bind하기 전에 다른 Pod가 자리를 가져갈 수 있습니다. GPU 노드를 Kueue 전용으로 쓰려면 **ValidatingAdmissionPolicy로 Kueue 밖 GPU Pod를 막는 것**이 필요합니다(S7b). 정책은 Kueue가 admission 때 Pod에 붙이는 `kueue.x-k8s.io/cluster-queue-name` label을 확인합니다. `queue-name` label은 Pod에 복사되지 않으므로 이 label로 검사하면 Kueue Pod까지 막힙니다(첫 실행에서 실제로 발생). 다만 사용자가 일반 Pod에 이 label을 직접 붙이면 통과하므로, 엄격하게 하려면 Kueue가 관리하는 Pod인지(ownerReference가 Kueue 연동 Job인지, scheduling gate 등)를 추가로 확인해야 합니다.
- 쿼터는 숫자일 뿐이라 **실제 노드 상태**(cordon, 장애)와 어긋날 수 있습니다. 이때 TAS를 켠 flavor는 admission 단계에서 막아 주고, TAS가 없으면 `waitForPodsReady` timeout 동안 GPU가 놉니다. **GPU flavor에는 TAS를 켜 두는 것을 권장합니다.**

### Phase 2-1. Volcano v1.16.1

Queue 구성: team-a `deserved` 32 / team-b 16 / team-c 16, `capability` 64, `reclaimable: true`. 스케줄러 설정은 `enqueue, allocate, preempt, reclaim, backfill` action과 `priority, gang, drf, predicates, capacity, nodeorder, binpack` 플러그인입니다. Job은 Kueue 테스트와 같은 batch/v1 Job에 PodGroup(`minMember` = Pod 수)을 연결했습니다. 매니페스트: [manifests/volcano/](manifests/volcano/)

| ID | 시나리오 (Kueue 대응) | 실제 결과 | 판정 |
|---|---|---|---|
| V0 | Phase 0 deadlock 조건 (S5a) | 3번 모두 한 Job은 Pod 10개 전부 Running, 다른 Job은 0개(`NotEnoughResources`). **GPU를 붙잡고 노는 Pod 없음** | ✅ [로그](results/phase2-volcano/v0-gang-deadlock.md) |
| V2 | 같은 큐 우선순위 선점 (S2) | `backoffLimit: 0`: low Job 2개(32장)가 깨지고 둘 다 Failed, 16장이 놂. **`backoffLimit: 6`: low 1개(16장)만 선점되고 Pod가 다시 만들어져 대기, team-a 32/32 사용** | ⚠️ [1차](results/phase2-volcano/v2-priority-preemption.md) / ✅ [재실행](results/phase2-volcano-backoff6/v2-priority-preemption.md) |
| V3 | 빌려 쓰기와 회수 (S3) | `backoffLimit: 6`: B 제출 후 A가 64 → 48로 **필요한 16장만** 회수. evict를 Pod 단위로 해서 A의 Job 2개에서 Pod 1개씩 빠진 뒤 하나는 다시 모여 실행 | ✅ [로그](results/phase2-volcano-backoff6/v3-borrow-reclaim.md) |
| V4 | 공정 분배 (S4) | 최종 A 32 / B 32. C의 빈 16장이 **전부 나중에 온 B로** 감(Kueue는 8/8). 전환 중에 GPU가 놂(30초 후 24장, 120초 후 16장) | ⚠️ [로그](results/phase2-volcano-backoff6/v4-fair-sharing.md) |
| V5 | 노드 부족: cordon 후 64장 Job (S5b/S5c) | 8개를 다 놓을 수 없으니 **하나도 bind하지 않음**(Pending 8). uncordon 30초 후 8개 한꺼번에 Running | ✅ [로그](results/phase2-volcano/v5-gang-node-shortage.md) |

**Volcano 정리**
- **Pod 단위 gang**이라 실제 노드 상태를 보고 배치합니다. 노드가 부족해도 일부만 뜨는 일이 없습니다(V5). Kueue는 TAS를 켜야 같은 효과가 납니다.
- 선점과 회수는 **Pod를 evict**하는 방식입니다. batch/v1 Job을 `backoffLimit: 0`으로 쓰면 선점된 Job이 바로 **Failed**가 되고, 상태가 꼬여 과잉 선점까지 일어났습니다.

> [!WARNING]
> Volcano에서 batch/v1 Job을 쓸 때는 `backoffLimit`을 넉넉히 두거나, `policies: [{event: PodEvicted, action: RestartJob}]`이 있는 **Volcano Job(vcjob)** 을 써야 선점된 작업이 다시 실행됩니다. Kueue는 선점할 때 Job을 **suspend**하고 큐로 돌려보내므로 이 문제가 없습니다.

### Phase 2-2. KAI Scheduler v0.22.0

Queue 구성: 부모 `gpu-pool` 아래 team-a `quota` 32 / team-b 16 / team-c 16, `limit` 64, `overQuotaWeight` 1. Job은 같은 batch/v1 Job에 `kai.scheduler/batch-min-member` annotation(= Pod 수)을 붙여 gang을 걸었습니다. PriorityClass는 KAI 기본값인 `train`(50)을 low/normal로, `build-preemptible`(75)을 high로 썼습니다. 모두 `backoffLimit: 6`입니다. 매니페스트: [manifests/kai/](manifests/kai/)

> [!NOTE]
> **KAI의 preemptible 구분**: PriorityClass 값이 **100 이상이면 non-preemptible**이 됩니다. non-preemptible 작업은 선점당하지 않는 대신 자기 큐의 `quota` 안에서만 실행되고 빌려 쓰기(over-quota)를 할 수 없습니다. 기본 제공 PriorityClass는 `train`(50), `build-preemptible`(75), `build`(100), `inference`(125)입니다.

| ID | 시나리오 (Kueue 대응) | 실제 결과 | 판정 |
|---|---|---|---|
| K0 | Phase 0 deadlock 조건 (S5a) | 3번 모두 한 Job은 Pod 10개 전부 Running, 다른 Job은 0개(`OverLimit`). 낭비 없음 | ✅ [로그](results/phase2-kai/k0-gang-deadlock.md) |
| K2 | 같은 큐 우선순위 선점 (S2) | low Job **하나의 Pod 2개를 함께** evict(필요한 16장만), team-a 32/32 유지 | ✅ [로그](results/phase2-kai/k2-priority-preemption.md) |
| K3 | 빌려 쓰기와 회수 (S3) | A의 가장 최근 Job **하나를 통째로** 회수, 64 → 48 | ✅ [로그](results/phase2-kai/k3-borrow-reclaim.md) |
| K4 | 공정 분배 (S4) | C의 빈 16장을 **A 8 / B 8**로 나눔(A 40, B 24). 전환 중에도 64장 모두 사용. A가 끝난 뒤 B가 48장 사용 | ✅ [로그](results/phase2-kai/k4-fair-sharing.md) |
| K5 | 노드 부족: cordon 후 64장 Job (S5b/S5c) | "Resources were found for 7 pods while 8 are required"로 하나도 bind하지 않음. uncordon 30초 후 8개 Running | ✅ [로그](results/phase2-kai/k5-gang-node-shortage.md) |

**KAI 정리**
- 시나리오 5개가 모두 기대대로 동작했고, **선점과 회수를 gang(Job) 단위로** 해서 가장 깔끔했습니다.
- Queue에 `preemptMinRuntime`, `reclaimMinRuntime`(최소 실행 시간을 보장한 뒤에만 선점이나 회수 허용)이 있습니다. Kueue와 Volcano에는 없는 운영 정책입니다.
- PriorityClass 100이 preemptible 여부를 가르는 기준이라, **기존 PriorityClass 체계를 그대로 가져오면** 의도치 않게 빌려 쓰기가 막힐 수 있습니다.

### Phase 2 비교: 같은 시나리오, 스케줄러별 결과

| 시나리오 | 기본 kube-scheduler | Kueue | Volcano | KAI Scheduler |
|---|---|---|---|---|
| deadlock 조건 (Pod 10 × GPU 4 Job 2개) | ❌ deadlock 2/5, partial 3/5 | ✅ Job 단위 admission | ✅ Pod 단위 gang | ✅ Pod 단위 gang |
| 같은 큐 우선순위 선점 | - | ✅ Job 1개 suspend | ✅ 필요한 만큼(`backoffLimit` > 0 필요) | ✅ Job 1개 통째로 |
| 빌려 쓰기와 회수 | - | ✅ Job 1개 suspend | ✅ 필요한 만큼, Pod 단위 evict | ✅ Job 1개 통째로 |
| 공정 분배 (빈 16장) | - | ✅ 8 / 8 | ⚠️ 0 / 16, 전환 중 GPU 놂 | ✅ 8 / 8 |
| 노드 부족 (쿼터 ≥ 실제 GPU) | - | ✅ TAS flavor는 admission 거부 / ⚠️ TAS 없으면 timeout까지 GPU 놂 | ✅ bind하지 않음 | ✅ bind하지 않음 |
| 선점된 Job 처리 | - | **suspend 후 재대기**(Job 실패 없음) | Pod evict(`backoffLimit: 0`이면 Job Failed) | Pod evict(`backoffLimit: 0`이면 Job Failed) |
| 스케줄러 형태 | - | kube-scheduler 그대로 + admission | kube-scheduler 대체 | kube-scheduler 대체 |

### Phase 3~4

실제 GPU(L4, A100 MIG)와 KWOK 대규모 테스트 결과를 이어서 채웁니다.

---

## 6. 솔루션별 레퍼런스

공개 자료로 확인한 사례만 넣었습니다(2026-12-29 기준). 회사 이름이 공개된 사례를 우선했고, 규모는 출처에 수치가 있을 때만 적었습니다. "ADOPTERS 등재"는 프로젝트 ADOPTERS 파일에 이름만 있다는 뜻입니다.

### Kueue

| 회사 | 용도 | 규모 | 도입 이유 / 비고 | 출처 |
|---|---|---|---|---|
| AI21 Labs | LLM 학습(단일·멀티노드), RL용 추론, 디버그 Pod | GKE 클러스터 1개에 약 **10,000 GPU**를 여러 팀이 공유. 우선순위 워크로드 시작 시간 83% 단축, 단편화 15% → 8% | GPU를 슬랙으로 수동 협상하던 문제. YuniKorn, Volcano와 비교한 뒤 "단순성과 통합"으로 Kueue 선택. TAS, Admission Fair Sharing 사용 | [블로그](https://www.ai21.com/blog/how-ai21-manages-its-gpu-fleet-with-kueue/) (2026-10) |
| Netflix | 사내 배치·ML 컴퓨트 플랫폼(자체 배치 시스템 대체) | 프로덕션에서 **수백만 개 배치 워크로드**. 마이그레이션 4주 | kube-scheduler를 대체하지 않아 기존 스케줄링 프로파일과 호환됨. Ray 지원 | [InfoQ](https://www.infoq.com/news/2026/08/netflix-kueue-kubernetes-batch/) (2026-08) |
| China Merchants Bank | LLM 학습, LoRA 멀티테넌트 파인튜닝, 추론 | 이기종 가속기 **약 10,000장**. 평균 사용률 35% → 60% 이상(스택 전체 효과) | 일부 Pod만 떠서 자원을 잡고 대기하는 문제를 막으려고 도입. HAMi, Ray, vLLM 함께 사용 | [CNCF case study](https://www.cncf.io/case-studies/china-merchants-bank-2/) |
| Wayve | 자율주행 데이터 처리, 추론(평가, 합성 데이터) | 클러스터당 **1,000+ GPU 노드**, 피크 약 10만 동시 워크로드. 사용률 85% → 97% | 대기 Pod 수만 개로 스케줄러 부하가 크고 소규모 팀이 기아 상태였음 | [KubeCon EU 2026](https://youtu.be/QblJjpN15R8) (수치는 [2차 요약](https://www.zenml.io/llmops-database/fair-gpu-scheduling-for-autonomous-driving-ai-inference)) |
| Runway | 영상 생성 모델 사전학습, 실시간 추론, 실험 | 사용률 20%p 이상 상승(규모 미공개) | 팀별 보장과 높은 사용률을 동시에 원함. Volcano보다 별도 스케줄러가 필요 없는 점을 선호. Ray 함께 사용 | [블로그](https://runway.com/news/engineering/no-idle-gpus-managing-research-compute-at-runway) (2026-04) |
| Apple | 멀티테넌트 배치·AI/ML 플랫폼 | 미공개 | Fair Sharing, 팀 계층, 선점으로 보장 쿼터 회수 | [KubeCon NA 2024](https://colocatedeventsna2024.sched.com/event/1izqO/) |
| CERN | 고에너지물리 배치의 멀티클러스터 분배(MultiKueue) | 미공개 | 온프레미스·클라우드에 걸쳐 GPU 분배 | [KubeCon NA 2024 키노트](https://kccncna2024.sched.com/event/1iCOV/) |
| Roblox | 멀티클러스터·멀티리전 GPU 풀에서 학습(RayJob) | 미공개 | MultiKueue, DRA 사용 | [KubeCon NA 2026 리캡](https://speakerdeck.com/everpeace/kubernetes-meetup-tokyo-75-kubecon-na-2026-recap) |
| Meta, Cohere, Ant Group, Shopee, Canva, CyberAgent, LY Corporation, Preferred Networks, Etsy, IBM Research 등 | 학습·추론, TAS, 멀티클러스터 | ADOPTERS 등재(규모 미공개) | | [adopters](https://kueue.sigs.k8s.io/community/adopters/) |

**플랫폼 통합**: Google Cloud GKE(공식 튜토리얼, 5만 TPU 칩 학습 Job과 13만 노드 실험 클러스터에서 사용 — [블로그](https://cloud.google.com/blog/products/containers-kubernetes/how-we-built-a-130000-node-gke-cluster)), **AWS SageMaker HyperPod on EKS**(Task governance add-on이 내부적으로 Kueue 사용 — [문서](https://docs.aws.amazon.com/sagemaker/latest/dg/sagemaker-hyperpod-eks-operate-console-ui-governance-setup-task-governance.html)), Red Hat OpenShift AI(Red Hat build of Kueue), CoreWeave CKS.

### Volcano

| 회사 | 용도 | 규모 | 도입 이유 / 비고 | 출처 |
|---|---|---|---|---|
| iFLYTEK | 대규모 AI 모델 학습·추론, 공유 GPU 플랫폼 | GPU 사용률 40% 상승, 장애 복구 70% 단축(노드 수 미공개) | 자원 경합과 낮은 사용률. gang, binpack, HAMi-core(GPU 분할) 사용. 2025 CNCF End User Case Study 수상 | [CNCF](https://www.cncf.io/case-studies/iflytek/) |
| NVIDIA (DGX Cloud 내부) | 분산 학습, 배치 추론 | L40S 4-GPU 노드 기반. 완전히 빈 노드 18 → 214대, 점유율 약 90% | gang만 쓰면 단편화가 생겨 binpack 플러그인 사용 | [NVIDIA 블로그](https://developer.nvidia.com/blog/practical-tips-for-preventing-gpu-fragmentation-for-volcano-scheduler/) (2025-03) |
| Ruitian Capital | 퀀트 HPC 오프라인 배치 | 노드 약 200대, 하루 Pod 10만~30만 개 | YARN에서 이전. gang과 fair scheduling | [CNCF 블로그](https://www.cncf.io/blog/2021/03/26/how-ruitian-used-volcano-to-run-large-scale-offline-hpc-jobs/) (2021) |
| ING Bank | 빅데이터 분석(Spark), TF/PyTorch | 프로젝트 400개 이상 | Hadoop/K8s 정적 분할로 야간에 자원이 놀았음. queue, DRF, reclaim | [Volcano 블로그](https://volcano.sh/blog/ING_case-en) (2022) |
| Xiaohongshu | 추천·검색·광고 모델 학습, Flink | 파라미터 수천억 개 모델, 학습 처리량 10~20% 향상 | Pod 단위 스케줄링의 부분 할당과 deadlock 해결 | [Volcano 블로그](https://volcano.sh/blog/xiaohongshu-en) (2021) |
| iQIYI | 딥러닝 플랫폼(TF PS/worker, Horovod/MPI) | 미공개 | Mesos에서 이전. queue, quota, gang | [Volcano 블로그](https://volcano.sh/blog/aiqiyi-en) (2021) |
| Huawei Cloud, Tencent, Baidu, DiDi, Zoom, SenseTime, Pinterest(Ray) 등 | 학습, MPI, Spark, Ray | ADOPTERS 등재(Production, 규모 미공개) | | [adopters](https://github.com/volcano-sh/community/blob/master/adopters.md) |

**플랫폼 통합**: Huawei Cloud CCE(Volcano Scheduler add-on), AWS EMR on EKS(Spark용 custom scheduler 튜토리얼), Apache Spark 3.3+(batch scheduler로 내장 지원). **한국**: kt NexR(Spark 스케줄러, Evaluation 단계)가 ADOPTERS에 등재되어 있습니다.

### KAI Scheduler

2025-04에 오픈소스로 공개된 CNCF Sandbox 프로젝트입니다. **오픈소스 KAI 사용 사례**와 **상용 NVIDIA Run:ai 고객 사례**를 구분했습니다.

| 회사 | 구분 | 용도 | 규모 | 출처 |
|---|---|---|---|---|
| Nebius | 오픈소스 KAI | GPU 클라우드. 단일 GPU 풀 스케줄링, 마켓플레이스 제공 | ADOPTERS 등재(Production) | [블로그](https://nebius.com/blog/posts/nvidia-run-ai-open-source-nebius-applications) |
| Cantina | 오픈소스 KAI | 팀 간 GPU reservation과 공정성 | ADOPTERS 등재(Production) | [KubeCon EU 2026](https://www.youtube.com/watch?v=O-OEqmvCkYg) |
| Lightning AI | 오픈소스 KAI | 자사 플랫폼 통합 | ADOPTERS 등재 | 같은 발표 |
| NVIDIA OSMO | 오픈소스 KAI | Physical AI(학습, 시뮬레이션) | ADOPTERS 등재(Production) | [ADOPTERS](https://github.com/kai-scheduler/KAI-Scheduler/blob/main/ADOPTERS.md) |
| EPFL (RCP 클러스터) | 상용 Run:ai | 대학 공용 멀티테넌트 연구 GPU 클러스터 | **700+ GPU**(H200, H100, A100, V100) | [EPFL](https://www.epfl.ch/research/facilities/rcp/rcp-cluster-service-description/) |
| London Medical Imaging & AI Centre (KCL) | 상용 Run:ai | NHS 의료영상 AI 학습 | GPU 사용률 2배(벤더 보도자료) | [보도자료](https://www.prnewswire.com/news-releases/runai-supports-ai-centre-to-speed-up-machine-learning-particularly-in-the-fight-against-covid-19-301090026.html) (2020) |
| NVIDIA IT | 상용 Run:ai | 사내 AI factory(에이전트, RAG, LLM 벤치마크) | HGX B200 기반(GPU 수 미공개) | [NVIDIA](https://www.nvidia.com/en-us/case-studies/ai-factory-drives-enterprise-innovation-at-scale/) |

**통합**: Kubeflow Trainer, KubeRay, NVIDIA Dynamo(Grove), vCluster, ZenML 등. **한국**: Todea(GKE에서 GPU 공유 벤치마크, Evaluation)가 ADOPTERS에 등재되어 있습니다.

### Coscheduling 플러그인

- ADOPTERS 파일이 없고, **회사 이름이 공개된 프로덕션 사례는 찾지 못했습니다.**
- Kubeflow Trainer(`PodGroupPolicy: coscheduling`)와 Red Hat OpenShift Secondary Scheduler Operator를 통해 "gang 부품"으로 쓰입니다([Kubeflow 문서](https://trainer.kubeflow.org/en/latest/operator-guides/job-scheduling/coscheduling.html)).
- Kubernetes 네이티브 gang scheduling(v1.35 alpha, v1.38 beta)으로 역할이 옮겨 가고 있습니다.

### (참고) Apache YuniKorn

Pinterest(Spark 배치, YARN 대체 — [InfoQ](https://www.infoq.com/news/2026/01/pinterest-kubernetes-bigdata/)), Cloudera Data Engineering(Spark), AWS EMR on EKS 튜토리얼 등 **Spark 중심 빅데이터 배치**에서 주로 쓰입니다. GPU/LLM 학습 쪽 공개 사례는 찾지 못했습니다.

### 레퍼런스 요약

| 솔루션 | 주요 사용자 | 공개 최대 규모 | 채택 성숙도 |
|---|---|---|---|
| Kueue | 클라우드 기반 AI 기업, 대형 인터넷·금융 (Netflix, AI21, Wayve, CMB) | GPU 약 1만 장(AI21, CMB), GKE 13만 노드 실험 | **가장 높음**. GKE, SageMaker HyperPod, OpenShift AI, CoreWeave에 내장 |
| Volcano | 중국 인터넷·AI 기업 중심 (Huawei, Tencent, Baidu, iFLYTEK) + ING, Zoom | 노드 약 200대, 하루 Pod 30만 개(Ruitian) | 높음. Spark, Huawei CCE에 내장. 정량 규모가 공개된 사례는 적고 오래된 것이 많음 |
| KAI Scheduler | GPU 클라우드·플랫폼 공급자 (Nebius, Lightning AI) | 오픈소스 사례 규모 미공개. 상용 Run:ai로는 EPFL 700+ GPU | 오픈소스로는 초기. 엔진 자체는 상용 Run:ai에서 검증됨 |
| Coscheduling | Kubeflow, OpenShift를 통한 간접 사용 | 공개 사례 없음 | 낮음. Kubernetes 네이티브 gang으로 대체되는 중 |

> [!WARNING]
> 한국 기업(네이버, 카카오, 삼성, SK, KT, LG, 쿠팡, 토스)의 Production 공개 사례는 다섯 솔루션 모두에서 찾지 못했습니다. Netflix와 Pinterest 원문은 접근이 막혀 InfoQ 기사로 대신 확인했고, Wayve 수치는 2차 출처입니다.

---

## 7. 선점 정책 지원 현황과 Kueue 확장

### 기본 기능으로 안 되거나 제한적인 선점 관련 정책

| # | 정책 | Kueue v0.21.2 | Volcano v1.16.1 | KAI Scheduler v0.22.0 |
|---|---|---|---|---|
| 1 | 최소 실행 시간 보장 ("시작 후 30분은 선점 금지") | ❌ ClusterQueue preemption 필드에 없음 | 확인 못 함 | ✅ Queue `preemptMinRuntime`, `reclaimMinRuntime` |
| 2 | 선점 유예 (checkpoint 저장 시간 주기) | ⚠️ `terminationGracePeriodSeconds`로 SIGTERM 후 대기만 | ⚠️ 같음 | ✅ PodGroup `preemptionDelay` |
| 3 | 선점 빈도 제한 ("10분에 5회까지") | 🧪 alpha `PreemptionLimit` (`limit`, `windowSeconds`) | ❌ | 확인 못 함 |
| 4 | 선점 대상 선택 규칙 커스터마이즈 | 🧪 alpha `PreemptionConfig` (label selector, Workload 숫자 label 비교) | ❌ 플러그인 개발 필요 | ❌ |
| 5 | 데드라인/SLA 기반 선점 | ❌ | ❌ | ❌ |
| 6 | 사용량 기반 동적 우선순위 | ⚠️ Admission Fair Sharing은 순서만 바꿈 | ⚠️ proportion/DRF로 일부 | ⚠️ fairness로 일부 |
| 7 | 스케줄러 밖 Pod 단위 선점이 gang을 깨는 것 차단 | ❌ 제어 불가 (S7에서 경합 확인) | 자체 스케줄러라 해당 없음 | 자체 스케줄러라 해당 없음 |
| 8 | 일부 Pod만 선점 (Job을 줄여서 계속 실행) | 🧪 `ElasticJobsViaWorkloadSlices` 확인 필요 | 확인 못 함 | 확인 못 함 |

> [!NOTE]
> 🧪는 Kueue 0.21.2 CRD에서 확인한 **alpha API**입니다(feature gate `ConfigurablePreemptions`, `ConfigurablePreemptionLimits`, 기본 꺼짐). 동작은 S10에서 확인하고, alpha라서 이후 버전에서 바뀔 수 있습니다.

### Kueue 위에 확장으로 개발할 수 있는가

Kueue에는 kube-scheduler 같은 plugin 인터페이스가 없어서 **선점 알고리즘 자체를 바꾸려면 fork**해야 합니다. 다만 아래 확장 지점을 쓰면 **Kueue 바깥의 작은 controller**로 대부분의 정책을 만들 수 있습니다.

| 확장 지점 | 동작 | 만들 수 있는 정책 |
|---|---|---|
| Job의 `kueue.x-k8s.io/priority-class` label 변경 | Workload 우선순위가 갱신됨(`JobsWatchWorkloadPriorityClasses` 기본 켜짐) | 데드라인이 다가오면 우선순위 올리기(5), 사용량 많은 팀 내리기(6) — S9에서 확인 |
| Workload 숫자 label + `PreemptionConfig` (alpha) | controller가 붙인 숫자 label을 비교해서 선점 후보 결정 | 최소 실행 시간 보장(1), checkpoint 기반 대상 선택(4) — S10에서 확인 |
| `PreemptionLimit` (alpha) | 시간 창당 선점 횟수 제한 | 선점 빈도 제한(3) |
| AdmissionCheck + 커스텀 controller | admission 전에 외부 controller가 Ready/Retry 판단(ProvisioningRequest, MultiKueue가 이 API로 구현됨) | 예산, 승인, 데드라인 충족 가능성, 외부 용량 확인 |
| Workload `spec.active: false` | 외부에서 Workload 비활성화(evict, 재admission 금지) | 최대 실행 시간, 예산 초과 시 중단 |
| ValidatingAdmissionPolicy (Kubernetes) | Kueue를 거치지 않은 GPU Pod 생성 차단 | 스케줄러 밖 경합 예방(7) — S7b |
| jobframework / `externalFrameworks` | 자체 CRD를 Kueue Job으로 연동 | 사내 학습 플랫폼 CRD 연동 |

> [!TIP]
> **예: "시작 후 30분 선점 금지"를 Kueue에서 만들기**
> 1. controller가 Admitted Workload를 watch하다가 숫자 label `example.com/protected=1`을 붙이고, admit 30분 뒤 0으로 바꿉니다.
> 2. `PreemptionConfig` rule에서 `protected` 값을 비교해 보호 중인 Workload를 후보에서 뺍니다.
>
> PreemptionConfig가 기본 후보를 **제외**할 수 있는지, 후보를 **추가**만 하는지는 CRD 설명만으로는 분명하지 않습니다(`activationPolicy.trigger`의 `InsufficientQuota`는 추가 쪽으로 읽힘). S10에서 확인합니다.
