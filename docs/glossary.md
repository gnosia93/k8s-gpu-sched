# 용어 설명

이 저장소 문서에 나오는 용어를 정리했습니다. 공식 문서의 용어를 그대로 씁니다.

## 스케줄링 일반

> [!NOTE]
> **kube-scheduler**: Kubernetes 기본 스케줄러입니다. `Pending` 상태인 Pod를 **하나씩** 보고, 자원(CPU(Central Processing Unit), 메모리, `nvidia.com/gpu` 등)이 남는 노드에 배치합니다. Pod 여러 개를 "한 묶음"으로 다루지 않습니다.

> [!NOTE]
> **Gang scheduling (co-scheduling)**: 분산 학습 Job의 Pod 전체(예: 5개)를 **모두 배치할 수 있을 때만 한꺼번에** 배치하는 방식입니다(all-or-nothing). 일부만 배치되면 그 Pod들은 나머지 peer를 기다리며 GPU(Graphics Processing Unit)만 차지하게 됩니다. Job 두 개가 서로 GPU를 나눠 가지고 둘 다 시작하지 못하는 상태를 **deadlock**이라고 합니다. Job 단위(Kueue admission)와 Pod 단위(Volcano, KAI bind)의 차이는 [concepts.md](concepts.md#gang-scheduling의-job-단위와-pod-단위)에 있습니다.

> [!NOTE]
> **Extended resource**: Kubernetes가 기본으로 모르는 자원(예: `nvidia.com/gpu`)을 노드에 숫자로 광고하는 방식입니다. 보통 NVIDIA [device plugin](https://github.com/NVIDIA/k8s-device-plugin)이 값을 채우지만, `kubectl patch node --subresource=status`로 직접 넣을 수도 있습니다. 이 저장소의 "가짜 GPU 노드"는 이 방법을 씁니다. 스케줄러는 숫자만 보기 때문에 스케줄링 테스트에는 충분합니다.

> [!NOTE]
> **Device plugin**: kubelet에 장치(GPU 등)를 등록하고, Pod가 생성될 때 실제 장치를 컨테이너에 연결해 주는 컴포넌트입니다. NVIDIA는 `k8s-device-plugin`을 제공하고, [GPU Operator](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/index.html)가 이것을 드라이버, container toolkit과 함께 설치합니다.

> [!NOTE]
> **Preemption (선점)**: 우선순위가 높은 작업을 위해 이미 실행 중인 낮은 우선순위 작업을 종료(evict)시키는 것입니다.

## Kueue

> [!NOTE]
> **[Kueue](https://kueue.sigs.k8s.io/docs/overview/)**: Kubernetes SIG(Special Interest Group) Scheduling의 Job 큐잉 컨트롤러입니다. Job이 **언제 실행될지(admission)** 를 쿼터와 우선순위로 결정합니다. Pod를 노드에 배치하는 일은 여전히 kube-scheduler가 합니다. Kueue는 Job을 `suspend: true` 상태로 잡아 두었다가 쿼터가 확보되면 suspend를 풉니다.

> [!NOTE]
> **Admission**: Kueue가 Workload에 쿼터를 할당하고 실행을 허가하는 단계입니다. Admission된 Job만 Pod가 만들어집니다.

> [!NOTE]
> **Workload**: Kueue가 Job(batch/v1 Job, JobSet, PyTorchJob, RayJob 등)마다 만드는 객체입니다. 필요한 자원의 합계와 우선순위, admission 상태를 담고 있습니다.

> [!NOTE]
> **ResourceFlavor**: 같은 자원 이름(`nvidia.com/gpu`)이라도 종류가 다른 자원(L4, A100, H100, 가짜 GPU 등)을 구분하는 객체입니다. 노드 label과 연결됩니다.

> [!NOTE]
> **[ClusterQueue](https://kueue.sigs.k8s.io/docs/concepts/cluster_queue/)**: 클러스터 단위 쿼터 풀입니다. ResourceFlavor별로 `nominalQuota`(보장 쿼터), `borrowingLimit`(빌려 올 수 있는 한도), `lendingLimit`(빌려 줄 수 있는 한도)을 정합니다.

> [!NOTE]
> **LocalQueue**: namespace에 있는 큐입니다. 사용자는 Job에 `kueue.x-k8s.io/queue-name` label로 LocalQueue를 지정하고, LocalQueue는 하나의 ClusterQueue를 가리킵니다. 보통 팀마다 하나씩 둡니다.

> [!NOTE]
> **[Cohort](https://kueue.sigs.k8s.io/docs/concepts/cohort/)**: 서로 쿼터를 빌려 주고 빌려 올 수 있는 ClusterQueue 묶음입니다. 팀 A가 쓰지 않는 GPU를 팀 B가 빌려 쓰다가, 팀 A가 Job을 내면 회수(reclaim)합니다.

> [!NOTE]
> **[WorkloadPriorityClass](https://kueue.sigs.k8s.io/docs/concepts/workload_priority_class/)**: Kueue 전용 우선순위입니다. 큐 안의 순서와 선점 대상을 정합니다. Pod의 PriorityClass와 따로 관리할 수 있습니다.

> [!NOTE]
> **[Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/fair_sharing/)**: Cohort 안에서 각 ClusterQueue가 쓰는 자원 비율(`weight` 기준)을 맞추도록 admission과 선점을 조절하는 기능입니다.

> [!NOTE]
> **waitForPodsReady**: Admission된 Job의 Pod가 정해진 시간(`timeout`) 안에 모두 Ready가 되지 않으면 Job을 다시 suspend하고 큐로 돌려보내는 기능입니다. Kueue만으로 gang scheduling에 가까운 동작을 만드는 방법입니다.

> [!NOTE]
> **[TAS](https://kueue.sigs.k8s.io/docs/concepts/topology_aware_scheduling/) (Topology-Aware Scheduling)**: 노드가 물리적으로 어디에 있는지(같은 rack, 같은 block, 같은 네트워크 스위치 아래 등)를 고려해서 Pod를 배치하는 Kueue 기능입니다. 분산 학습에서는 GPU끼리 통신을 많이 하기 때문에, 같은 rack 안의 노드에 모여 있을수록 통신 지연이 짧고 학습이 빨라집니다. `Topology` 객체에 노드 label 계층(예: block → rack → hostname)을 정의하고, Job의 Pod template annotation에 `kueue.x-k8s.io/podset-required-topology`(반드시 같은 단위 안) 또는 `kueue.x-k8s.io/podset-preferred-topology`(가능하면 같은 단위 안)를 지정합니다. TAS는 Kueue가 Pod에 scheduling gate와 nodeSelector를 넣어서 **배치에도 관여**하는 예외적인 기능입니다.

## 다른 스케줄러

> [!NOTE]
> **[Volcano](https://volcano.sh/en/docs/)**: CNCF(Cloud Native Computing Foundation) 배치 스케줄러입니다. kube-scheduler 대신 쓰는 별도 스케줄러(`schedulerName: volcano`)이고, [PodGroup](https://volcano.sh/en/docs/podgroup/)(`minMember`)으로 Pod 단위 gang scheduling을 하고, Queue로 쿼터와 우선순위를 관리합니다.

> [!NOTE]
> **[KAI Scheduler](https://github.com/kai-scheduler/KAI-Scheduler)**: NVIDIA가 2024년에 인수한 Run:ai의 스케줄러를 2025년에 Apache 2.0으로 공개한 Kubernetes 스케줄러입니다. 저장소는 `kai-scheduler/KAI-Scheduler`(이전 `NVIDIA/KAI-Scheduler`)이고, kube-batch를 기반으로 만들었습니다. Volcano처럼 kube-scheduler를 대신하는 별도 스케줄러(`schedulerName: kai-scheduler`)입니다. 계층 큐(quota, over-quota weight, limit), fairness와 reclaim, PodGroup 기반 gang scheduling(podgrouper가 PodGroup을 자동 생성), GPU sharing(fractional GPU), bin-packing/spread, consolidation을 지원합니다. NVIDIA GPU Operator 설치를 전제로 합니다.

> [!NOTE]
> **Coscheduling 플러그인**: kubernetes-sigs/scheduler-plugins 프로젝트의 플러그인입니다. kube-scheduler에 PodGroup 기반 gang scheduling을 추가합니다.

## GPU

> [!NOTE]
> **[MIG](https://docs.nvidia.com/datacenter/tesla/mig-user-guide/) (Multi-Instance GPU)**: A100, H100 같은 GPU 하나를 하드웨어 수준에서 최대 7개의 독립된 GPU instance로 나누는 NVIDIA 기능입니다. 메모리와 연산 자원이 격리됩니다. L4는 지원하지 않습니다.

> [!NOTE]
> **Time-slicing**: GPU 하나를 여러 Pod가 시간을 나눠 쓰게 하는 NVIDIA device plugin 설정입니다. MIG와 달리 메모리가 격리되지 않습니다.

## 테스트 도구

> [!NOTE]
> **[KWOK](https://kwok.sigs.k8s.io/) (Kubernetes WithOut Kubelet)**: kubernetes-sigs 프로젝트입니다. 실제 서버 없이 가짜 Node와 Pod를 만들어 줍니다. controller가 kubelet 대신 노드 heartbeat와 Pod 상태(`Running`, `Succeeded`)를 API(Application Programming Interface) 서버에 보고합니다. 컨테이너는 실행되지 않습니다. 노드 수백 대 규모의 스케줄링 테스트를 EC2 비용 없이 할 때 씁니다.
