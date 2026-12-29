# k8s-gpu-scheduling

Kubernetes에서 GPU 작업을 스케줄링하는 오픈소스(Kueue, Volcano, KAI Scheduler, Coscheduling 플러그인)를 비교하고, Amazon EKS에서 직접 테스트한 결과를 정리한 저장소입니다.

- 용어 설명: [docs/glossary.md](docs/glossary.md)
- 테스트 계획: [docs/test-plan.md](docs/test-plan.md)
- 테스트 결과: [results/](results/) (진행 중)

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

### Kueue의 한계
- **Kueue는 admission 단계만 담당합니다.** Pod를 실제 노드에 배치하는 일은 kube-scheduler가 합니다. 그래서 Pod 단위의 엄격한 gang scheduling(co-scheduling)과는 다릅니다. 예외로 TAS를 쓰면 Kueue가 Pod에 scheduling gate와 nodeSelector를 넣어서 배치에도 관여합니다.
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
> **eBPF**: 커널을 고치지 않고 커널 안에서 작은 프로그램을 안전하게 실행하는 Linux 기술입니다. 시스템 콜, 함수 호출(kprobe/uprobe) 같은 이벤트를 애플리케이션 수정 없이 관측할 수 있어서 프로파일링과 모니터링에 많이 씁니다.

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
