# 사례와 솔루션별 레퍼런스

[← README](../README.md)

## 3. 참고 사례

### LG U+: EKS Hybrid Nodes로 온프레미스 GPU 통합
- **행사**: AWS(Amazon Web Services) "2026 Modern Agentic Application Day" (2026-04-10)
- **발표**: LG U+ MLOps개발팀
- **내용**:
  - 온프레미스 AI(Artificial Intelligence) 개발 환경을 Amazon EKS(Amazon Elastic Kubernetes Service) 기반 하이브리드로 전환했습니다. control plane은 EKS가 관리하고, 온프레미스 GPU(Graphics Processing Unit) 서버는 EKS Hybrid Nodes로 클러스터에 붙였습니다.
  - GPU를 하드웨어 단위로 고정 할당하던 방식을 수요 기반 동적 할당으로 바꿔 유휴 GPU를 줄였습니다.
- **출처**: https://www.thelec.net/news/articleView.html?idxno=6494

> [!TIP]
> **"고정 할당 → 수요 기반 동적 할당"의 뜻**: 고정 할당은 GPU 서버를 팀에 통째로 묶어 두는 방식이라, 그 팀이 쓰지 않는 동안 GPU가 놀게 됩니다. 동적 할당은 GPU를 하나의 풀로 모아 작업이 들어올 때마다 나눠 주는 방식입니다. 기사에는 구현 방법이 나오지 않지만, Kubernetes에서는 [Kueue](https://kueue.sigs.k8s.io/docs/overview/)의 [ClusterQueue](https://kueue.sigs.k8s.io/docs/concepts/cluster_queue/) 쿼터(팀별 보장량), [Cohort](https://kueue.sigs.k8s.io/docs/concepts/cohort/) borrowing(남는 GPU 빌려 쓰기), reclaim(돌려받기), [Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/fair_sharing/)으로 같은 구조를 만들 수 있습니다. 이 저장소의 [S1](test-scenarios.md#s1), [S3](test-scenarios.md#s3), [S4](test-scenarios.md#s4) 테스트가 이 구조를 검증합니다.

> [!NOTE]
> **EKS Hybrid Nodes**: 온프레미스나 다른 환경의 서버를 Amazon EKS 클러스터의 노드로 등록하는 기능입니다. control plane은 AWS가 관리하고 노드는 고객 데이터센터에 둡니다.

> [!WARNING]
> 내부 메모에 있던 "수천 명 규모 멀티테넌트용 커스텀 스케줄러와 TGI를 직접 만들어 KubeCon에서 데모"라는 내용은 **공개 출처를 확인하지 못했습니다.** 위 AWS 행사 발표에는 스케줄러 구현 방식, 멀티테넌트 규모, TGI(Hugging Face Text Generation Inference)가 나오지 않습니다.

## 6. 솔루션별 레퍼런스

공개 자료로 확인한 사례만 넣었습니다(2026-12-29 기준). 회사 이름이 공개된 사례를 우선했고, 규모는 출처에 수치가 있을 때만 적었습니다. "ADOPTERS 등재"는 프로젝트 ADOPTERS 파일에 이름만 있다는 뜻입니다.

### Kueue

| 회사 | 용도 | 규모 | 도입 이유 / 비고 | 출처 |
|---|---|---|---|---|
| AI21 Labs | LLM(Large Language Model) 학습(단일·멀티노드), RL(Reinforcement Learning)용 추론, 디버그 Pod | GKE(Google Kubernetes Engine) 클러스터 1개에 약 **10,000 GPU**를 여러 팀이 공유. 우선순위 워크로드 시작 시간 83% 단축, 단편화 15% → 8% | GPU를 슬랙으로 수동 협상하던 문제. YuniKorn, [Volcano](https://volcano.sh/en/docs/)와 비교한 뒤 "단순성과 통합"으로 Kueue 선택. [TAS(Topology-Aware Scheduling)](https://kueue.sigs.k8s.io/docs/concepts/topology_aware_scheduling/), Admission Fair Sharing 사용 | [블로그](https://www.ai21.com/blog/how-ai21-manages-its-gpu-fleet-with-kueue/) (2026-10) |
| Netflix | 사내 배치·ML(Machine Learning) 컴퓨트 플랫폼(자체 배치 시스템 대체) | 프로덕션에서 **수백만 개 배치 워크로드**. 마이그레이션 4주 | kube-scheduler를 대체하지 않아 기존 스케줄링 프로파일과 호환됨. Ray 지원 | [InfoQ](https://www.infoq.com/news/2026/08/netflix-kueue-kubernetes-batch/) (2026-08) |
| China Merchants Bank | LLM 학습, LoRA 멀티테넌트 파인튜닝, 추론 | 이기종 가속기 **약 10,000장**. 평균 사용률 35% → 60% 이상(스택 전체 효과) | 일부 Pod만 떠서 자원을 잡고 대기하는 문제를 막으려고 도입. HAMi, Ray, vLLM 함께 사용 | [CNCF(Cloud Native Computing Foundation) case study](https://www.cncf.io/case-studies/china-merchants-bank-2/) |
| Wayve | 자율주행 데이터 처리, 추론(평가, 합성 데이터) | 클러스터당 **1,000+ GPU 노드**, 피크 약 10만 동시 워크로드. 사용률 85% → 97% | 대기 Pod 수만 개로 스케줄러 부하가 크고 소규모 팀이 기아 상태였음 | [KubeCon EU(Europe) 2026](https://youtu.be/QblJjpN15R8) (수치는 [2차 요약](https://www.zenml.io/llmops-database/fair-gpu-scheduling-for-autonomous-driving-ai-inference)) |
| Runway | 영상 생성 모델 사전학습, 실시간 추론, 실험 | 사용률 20%p 이상 상승(규모 미공개) | 팀별 보장과 높은 사용률을 동시에 원함. Volcano보다 별도 스케줄러가 필요 없는 점을 선호. Ray 함께 사용 | [블로그](https://runway.com/news/engineering/no-idle-gpus-managing-research-compute-at-runway) (2026-04) |
| Apple | 멀티테넌트 배치·AI/ML 플랫폼 | 미공개 | Fair Sharing, 팀 계층, 선점으로 보장 쿼터 회수 | [KubeCon NA(North America) 2024](https://colocatedeventsna2024.sched.com/event/1izqO/) |
| CERN | 고에너지물리 배치의 멀티클러스터 분배([MultiKueue](https://kueue.sigs.k8s.io/docs/concepts/multikueue/)) | 미공개 | 온프레미스·클라우드에 걸쳐 GPU 분배 | [KubeCon NA 2024 키노트](https://kccncna2024.sched.com/event/1iCOV/) |
| Roblox | 멀티클러스터·멀티리전 GPU 풀에서 학습(RayJob) | 미공개 | MultiKueue, DRA(Dynamic Resource Allocation) 사용 | [KubeCon NA 2026 리캡](https://speakerdeck.com/everpeace/kubernetes-meetup-tokyo-75-kubecon-na-2026-recap) |
| Meta, Cohere, Ant Group, Shopee, Canva, CyberAgent, LY Corporation, Preferred Networks, Etsy, IBM Research 등 | 학습·추론, TAS, 멀티클러스터 | ADOPTERS 등재(규모 미공개) | | [adopters](https://kueue.sigs.k8s.io/community/adopters/) |

**플랫폼 통합**: Google Cloud GKE(공식 튜토리얼, 5만 TPU(Tensor Processing Unit) 칩 학습 Job과 13만 노드 실험 클러스터에서 사용 — [블로그](https://cloud.google.com/blog/products/containers-kubernetes/how-we-built-a-130000-node-gke-cluster)), **AWS SageMaker HyperPod on EKS**(Task governance add-on이 내부적으로 Kueue 사용 — [문서](https://docs.aws.amazon.com/sagemaker/latest/dg/sagemaker-hyperpod-eks-operate-console-ui-governance-setup-task-governance.html)), Red Hat OpenShift AI(Red Hat build of Kueue), CoreWeave CKS(CoreWeave Kubernetes Service).

### Volcano

| 회사 | 용도 | 규모 | 도입 이유 / 비고 | 출처 |
|---|---|---|---|---|
| iFLYTEK | 대규모 AI 모델 학습·추론, 공유 GPU 플랫폼 | GPU 사용률 40% 상승, 장애 복구 70% 단축(노드 수 미공개) | 자원 경합과 낮은 사용률. gang, binpack, HAMi-core(GPU 분할) 사용. 2025 CNCF End User Case Study 수상 | [CNCF](https://www.cncf.io/case-studies/iflytek/) |
| NVIDIA (DGX Cloud 내부) | 분산 학습, 배치 추론 | L40S 4-GPU 노드 기반. 완전히 빈 노드 18 → 214대, 점유율 약 90% | gang만 쓰면 단편화가 생겨 binpack 플러그인 사용 | [NVIDIA 블로그](https://developer.nvidia.com/blog/practical-tips-for-preventing-gpu-fragmentation-for-volcano-scheduler/) (2025-03) |
| Ruitian Capital | 퀀트 HPC(High Performance Computing) 오프라인 배치 | 노드 약 200대, 하루 Pod 10만~30만 개 | YARN(Yet Another Resource Negotiator)에서 이전. gang과 fair scheduling | [CNCF 블로그](https://www.cncf.io/blog/2021/03/26/how-ruitian-used-volcano-to-run-large-scale-offline-hpc-jobs/) (2021) |
| ING Bank | 빅데이터 분석(Spark), TF(TensorFlow)/PyTorch | 프로젝트 400개 이상 | Hadoop/K8s 정적 분할로 야간에 자원이 놀았음. queue, DRF(Dominant Resource Fairness), reclaim | [Volcano 블로그](https://volcano.sh/blog/ING_case-en) (2022) |
| Xiaohongshu | 추천·검색·광고 모델 학습, Flink | 파라미터 수천억 개 모델, 학습 처리량 10~20% 향상 | Pod 단위 스케줄링의 부분 할당과 deadlock 해결 | [Volcano 블로그](https://volcano.sh/blog/xiaohongshu-en) (2021) |
| iQIYI | 딥러닝 플랫폼(TF PS(Parameter Server)/worker, Horovod/MPI) | 미공개 | Mesos에서 이전. queue, quota, gang | [Volcano 블로그](https://volcano.sh/blog/aiqiyi-en) (2021) |
| Huawei Cloud, Tencent, Baidu, DiDi, Zoom, SenseTime, Pinterest(Ray) 등 | 학습, MPI(Message Passing Interface), Spark, Ray | ADOPTERS 등재(Production, 규모 미공개) | | [adopters](https://github.com/volcano-sh/community/blob/master/adopters.md) |

**플랫폼 통합**: Huawei Cloud CCE(Volcano Scheduler add-on), AWS EMR(Amazon EMR, 이전 이름 Elastic MapReduce) on EKS(Spark용 custom scheduler 튜토리얼), Apache Spark 3.3+(batch scheduler로 내장 지원). **한국**: kt NexR(Spark 스케줄러, Evaluation 단계)가 ADOPTERS에 등재되어 있습니다.

### KAI Scheduler

2025-04에 오픈소스로 공개된 CNCF Sandbox 프로젝트입니다. **오픈소스 KAI 사용 사례**와 **상용 NVIDIA Run:ai 고객 사례**를 구분했습니다.

| 회사 | 구분 | 용도 | 규모 | 출처 |
|---|---|---|---|---|
| Nebius | 오픈소스 KAI | GPU 클라우드. 단일 GPU 풀 스케줄링, 마켓플레이스 제공 | ADOPTERS 등재(Production) | [블로그](https://nebius.com/blog/posts/nvidia-run-ai-open-source-nebius-applications) |
| Cantina | 오픈소스 KAI | 팀 간 GPU reservation과 공정성 | ADOPTERS 등재(Production) | [KubeCon EU 2026](https://www.youtube.com/watch?v=O-OEqmvCkYg) |
| Lightning AI | 오픈소스 KAI | 자사 플랫폼 통합 | ADOPTERS 등재 | 같은 발표 |
| NVIDIA OSMO | 오픈소스 KAI | Physical AI(학습, 시뮬레이션) | ADOPTERS 등재(Production) | [ADOPTERS](https://github.com/kai-scheduler/KAI-Scheduler/blob/main/ADOPTERS.md) |
| EPFL(École Polytechnique Fédérale de Lausanne) (RCP(Research Computing Platform) 클러스터) | 상용 Run:ai | 대학 공용 멀티테넌트 연구 GPU 클러스터 | **700+ GPU**(H200, H100, A100, V100) | [EPFL](https://www.epfl.ch/research/facilities/rcp/rcp-cluster-service-description/) |
| London Medical Imaging & AI Centre (KCL(King's College London)) | 상용 Run:ai | NHS(National Health Service) 의료영상 AI 학습 | GPU 사용률 2배(벤더 보도자료) | [보도자료](https://www.prnewswire.com/news-releases/runai-supports-ai-centre-to-speed-up-machine-learning-particularly-in-the-fight-against-covid-19-301090026.html) (2020) |
| NVIDIA IT(Information Technology) | 상용 Run:ai | 사내 AI factory(에이전트, RAG(Retrieval-Augmented Generation), LLM 벤치마크) | HGX B200 기반(GPU 수 미공개) | [NVIDIA](https://www.nvidia.com/en-us/case-studies/ai-factory-drives-enterprise-innovation-at-scale/) |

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
| Kueue | 클라우드 기반 AI 기업, 대형 인터넷·금융 (Netflix, AI21, Wayve, CMB(China Merchants Bank)) | GPU 약 1만 장(AI21, CMB), GKE 13만 노드 실험 | **가장 높음**. GKE, SageMaker HyperPod, OpenShift AI, CoreWeave에 내장 |
| Volcano | 중국 인터넷·AI 기업 중심 (Huawei, Tencent, Baidu, iFLYTEK) + ING, Zoom | 노드 약 200대, 하루 Pod 30만 개(Ruitian) | 높음. Spark, Huawei CCE에 내장. 정량 규모가 공개된 사례는 적고 오래된 것이 많음 |
| [KAI Scheduler](https://github.com/kai-scheduler/KAI-Scheduler) | GPU 클라우드·플랫폼 공급자 (Nebius, Lightning AI) | 오픈소스 사례 규모 미공개. 상용 Run:ai로는 EPFL 700+ GPU | 오픈소스로는 초기. 엔진 자체는 상용 Run:ai에서 검증됨 |
| Coscheduling | Kubeflow, OpenShift를 통한 간접 사용 | 공개 사례 없음 | 낮음. Kubernetes 네이티브 gang으로 대체되는 중 |

> [!WARNING]
> 한국 기업(네이버, 카카오, 삼성, SK, KT, LG, 쿠팡, 토스)의 Production 공개 사례는 다섯 솔루션 모두에서 찾지 못했습니다. Netflix와 Pinterest 원문은 접근이 막혀 InfoQ 기사로 대신 확인했고, Wayve 수치는 2차 출처입니다.
