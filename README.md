# k8s-gpu-scheduling


## 스케줄링 (Gang scheduler / Queue / 정책 기반 우선순위)

네, Kueue가 상당 부분 지원합니다. 그래서 "정책·우선순위 기반 스케줄링을 구현한 오픈소스 스케줄러가 없다"는 문장은 너무 강합니다.

Kueue가 지원하는 것

Queue: ClusterQueue(클러스터 단위 쿼터)와 LocalQueue(네임스페이스/팀 단위)로 구성된 계층 큐
우선순위: WorkloadPriorityClass로 큐 안의 순서를 정하고, 우선순위가 높은 작업이 낮은 작업을 선점(preemption)
정책 기반 공유: Cohort를 이용한 쿼터 빌려주기/빌려오기(borrowing/lending), Fair Sharing
Gang에 가까운 동작: Job 전체를 한 번에 admit하는 all-or-nothing 방식이고, waitForPodsReady로 일부 Pod만 뜬 상태가 오래 이어지는 것을 막음
Topology-Aware Scheduling: GPU 노드의 토폴로지(랙, 블록)를 고려한 배치
한계

Kueue는 admission 단계(언제 어떤 Job을 들여보낼지)만 담당합니다. Pod를 실제 노드에 배치하는 일은 kube-scheduler가 합니다. 그래서 Pod 단위의 엄격한 gang scheduling(co-scheduling)과는 다릅니다. 이게 필요하면 Volcano, YuniKorn, NVIDIA KAI Scheduler(Run:ai 스케줄러를 오픈소스화한 것) 같은 대안이 있습니다.
사용량에 따라 우선순위를 동적으로 바꾸거나, 데드라인/SLA 기반으로 정렬하는 등 고객 고유의 비즈니스 규칙은 기본 기능만으로는 표현하기 어려울 수 있습니다.
문장 수정 제안

Kueue, Volcano, KAI Scheduler 등 오픈소스로 큐·우선순위·gang scheduling의 기본 기능은 확보할 수 있음. 다만 고객 고유의 정책(예: ○○)은 그대로 지원되지 않아 확장이나 커스텀 개발이 필요함.

○○ 자리에는 고객이 요구한 정책 중 Kueue로 표현할 수 없는 항목을 구체적으로 넣으면 됩니다. 고객 요구사항을 알려주시면 항목별로 Kueue 지원 여부를 정리해 드리겠습니다.

그리고 토스 사례(eBPF 기반 CPU/GPU 관측)는 스케줄링이 아니라 관측성(observability) 사례라서, 이 섹션보다 모니터링 섹션에 두는 편이 자연스럽습니다.

### 참고 ###
* LG U+ 플랫폼팀이 수천 명 규모 멀티테넌트용 커스텀 스케줄러와 TGI 를 직접 만들었고, Kube Con 에서 데모.
* 토스 eBPF 기반 풀스팩 모니터링을 직접 만들어 GPU/GPU 를 관측함.
