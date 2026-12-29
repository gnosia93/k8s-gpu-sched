# 대규모 분산 학습의 빠른 시작: 컨테이너 이미지 다운로드

[← README](../README.md)

> [!NOTE]
> "측정 결과(I1)"는 이 저장소에서 직접 잰 값입니다. "해결 방법" 표는 공식 문서와 AWS(Amazon Web Services) 블로그를 바탕으로 정리했고, 그중 **VPC endpoint**와 **미리 받아 두기**만 직접 확인했습니다.

## 측정 결과 (I1)

조건
- 이미지: `pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`(AWS Deep Learning Containers), **압축 10.2GB**
- 노드: m5.xlarge, gp3 EBS(Elastic Block Store) 80GB(3000 IOPS(Input/Output Operations Per Second), 125 MiB/s), EKS(Elastic Kubernetes Service) AL2023(Amazon Linux 2023) 기본 containerd(SOCI(Seekable OCI) 설정 안 함), AZ(Availability Zone) 2a/2b/2d에 고르게
- 단계마다 node group을 0대로 줄였다가 다시 늘렸습니다. 그래서 **모든 노드가 이미지를 처음 받는(cold) 상태**에서 쟀습니다. Pod는 `nodeName`으로 바로 놓아 스케줄러 영향을 뺐습니다.
- 경로 두 가지
  - **NAT(Network Address Translation) gateway:** public ECR(Elastic Container Registry, `public.ecr.aws`) → 인터넷 → NAT gateway 1개(AZ 2a) → 노드
  - **VPC(Virtual Private Cloud) endpoint:** 같은 이미지를 private ECR에 복사 → `ecr.api`·`ecr.dkr` interface endpoint + S3 gateway endpoint → 노드. public ECR용 VPC endpoint는 없어서 private ECR로 옮겨야 합니다.

p50·p90(50번째·90번째 백분위수)은 Pod별 "Pod 생성 → 컨테이너 시작" 시간이고, gang 시작 시간은 첫 Pod 생성부터 마지막 컨테이너 시작까지입니다.

| 노드 수 | NAT gateway: p50 | p90 | **gang 시작 시간** | VPC endpoint: p50 | p90 | **gang 시작 시간** |
|---|---|---|---|---|---|---|
| 8 | 279s | 279s | **281s** | 276s | 278s | **279s** |
| 16 | 278s | 281s | **284s** | 275s | 277s | **277s** |
| 32 | 294s | 360s | **498s** | 275s | 278s | **282s** |
| 64 | 346s | 437s | **712s** | 274s | 276s | **279s** |
| 128 | 456s | 625s | **789s** | 273s | 276s | **279s** |
| 미리 받아 둔 노드 8대 (I1c) | | | **1s** | | | |

- **NAT gateway 경로는 32대부터 늘어집니다.** 128대에서는 gang 시작 시간이 789초(13분)였고, 노드당 평균 속도는 약 22MB/s까지 떨어졌습니다. 전체 합계는 약 2.8GB/s(22Gbps)로 NAT gateway 상한(100Gbps)보다 훨씬 낮았습니다. 그래서 NAT gateway 공인 IP **하나**로 몰리는 요청을 public ECR이나 그 앞단이 제한하는 것으로 보입니다(추정).
- **VPC endpoint 경로는 128대까지 그대로입니다.** 노드 수와 관계없이 gang 시작 시간이 277~282초였습니다.
- **노드 하나의 상한은 약 275초(10.2GB, 약 37MB/s)입니다.** 경로와 노드 수에 상관없이 같습니다. 이 값은 노드 안에서 정해집니다. layer를 받아 압축을 풀고 gp3 디스크(125 MiB/s)에 쓰는 과정입니다. 이보다 빠르게 하려면 SOCI parallel pull, 더 빠른 디스크(instance store NVMe(Non-Volatile Memory Express), gp3 throughput 상향), 미리 받아 두기가 필요합니다.
- **미리 받아 두면 1초 안에 시작합니다**(I1c).
- **노드 1대만 받을 때(I1a)** 는 8.5GB 이미지로 219~221초였습니다. 한 노드(ip-192-168-100-32)만 296초였는데, 같은 노드가 두 번 모두 느렸습니다. 다른 테스트 Pod가 함께 돌던 기존 노드라서 그런 것으로 보입니다(원인 미확인). 처음 8대 측정(I1b, 기존 노드)이 377초로 느렸던 것도 같은 이유입니다. 새 노드로 다시 재니 281초였습니다.
- **Kueue `waitForPodsReady.timeout`은 2분이면 모자랍니다.** 이 이미지는 cold 노드에서 최소 4.5분이 걸립니다. NAT gateway 경로 128대에서는 13분이었습니다.

로그: [NAT gateway 16~128대, 8대](../results/i1-image-pull/i1-image-pull-scale.md) · [VPC endpoint 8~128대](../results/i1-image-pull/i1-image-pull-scale-vpce.md) · [노드 1대, 미리 받아 둔 경우](../results/i1-image-pull/i1-image-pull-cold.md) · [첫 측정](../results/i1-image-pull/i1-image-pull-run1.md) · 스크립트 [i1-image-pull.sh](../scripts/i1-image-pull.sh), [vpc-endpoints-ecr.sh](../infra/vpc-endpoints-ecr.sh)

> [!NOTE]
> - ECR interface endpoint는 서울에서 AZ 2a/2b/2c만 지원합니다(2d 없음). 2d 노드는 DNS(Domain Name System)로 다른 AZ의 endpoint에 연결됩니다. 이 연결로는 작은 API 요청만 오가고, layer는 S3 gateway endpoint로 받습니다. 그래도 2d 노드가 느리지 않았습니다.
> - 노드 containerd에서 이미지를 `ctr images rm`으로 지워도 content가 남아 다시 받는 데 1초가 걸렸습니다(무효로 처리한 2회차). cold 측정에는 새 노드나 한 번도 받지 않은 이미지를 써야 합니다.

## 왜 문제인가

- **gang scheduling에서는 가장 늦은 Pod가 시작 시간을 정합니다.** Pod 64개가 모두 떠야 학습이 시작되므로, 이미지를 가장 늦게 받은 노드 하나가 전체를 기다리게 합니다. 그동안 먼저 뜬 Pod는 GPU(Graphics Processing Unit)를 잡은 채 기다립니다.
- **AI(Artificial Intelligence)/ML(Machine Learning) 이미지는 큽니다.** CUDA(Compute Unified Device Architecture), PyTorch, NCCL(NVIDIA Collective Communications Library)이 들어간 학습 이미지는 10GB를 넘기 쉽습니다. [AWS 블로그](https://aws.amazon.com/blogs/containers/introducing-seekable-oci-parallel-pull-mode-for-amazon-eks/)의 예에서는 10.7GB 이미지가 기본 containerd로 약 1분 53초 걸렸습니다. 또 "image pull과 준비가 새 workload 시작 시간의 75% 이상을 차지할 수 있다"고 합니다.
- **노드 수만큼 같은 이미지를 동시에 받습니다.** 노드 64대 × 10GB = 640GB가 한꺼번에 registry에서 나갑니다. registry가 클러스터 밖에 있으면 NAT(Network Address Translation) gateway를 지나므로 대역폭과 데이터 처리 비용이 문제가 됩니다.
- **Kueue와 함께 쓸 때 주의할 점이 있습니다.** [`waitForPodsReady`](https://kueue.sigs.k8s.io/docs/tasks/manage/setup_wait_for_pods_ready/)의 `timeout`보다 이미지 다운로드가 오래 걸리면, Kueue가 아직 이미지를 받는 중인 Workload를 evict합니다. 이 저장소의 테스트 설정은 2분입니다. 큰 이미지를 쓰면 timeout을 **가장 느린 노드의 pull 시간보다 길게** 잡아야 합니다.

## 스케줄러가 해결해 주는가

**아니요. 비교한 스케줄러 중 이미지 다운로드를 줄여 주는 것은 없습니다.**
- kube-scheduler에는 [`ImageLocality`](https://kubernetes.io/docs/reference/scheduling/config/) 플러그인이 있습니다. 이미 이미지가 있는 노드에 **점수를 조금 더 주는 것**일 뿐, 이미지를 미리 받거나 나눠 주지는 않습니다.
- Kueue TAS(Topology-Aware Scheduling)는 노드를 직접 정해서 nodeSelector로 고정합니다. 그래서 `ImageLocality` 점수도 영향을 주지 못합니다.
- 따라서 이 문제는 **registry, 노드, 이미지** 쪽에서 풀어야 합니다.

## 해결 방법

| 방향 | 방법 | 효과 | 주의 |
|---|---|---|---|
| **이미지를 작게** | multi-stage build, 불필요한 패키지 제거, 자주 바뀌는 코드는 마지막 layer에 | 받는 양 자체가 줄어듭니다. base layer를 팀끼리 같이 쓰면 노드에 이미 있는 layer는 다시 받지 않습니다 | 빌드 규칙을 맞춰야 합니다 |
| | **모델 가중치와 데이터는 이미지 밖에** 둡니다: [Mountpoint for Amazon S3 CSI driver](https://github.com/awslabs/mountpoint-s3-csi-driver), [Amazon FSx for Lustre](https://docs.aws.amazon.com/fsx/latest/LustreGuide/what-is.html) | 이미지가 수 GB 줄어듭니다. 데이터는 학습 중에 병렬로 읽습니다 | 스토리지 구성이 필요합니다 |
| **가까운 곳에서 받기** | 같은 리전의 Amazon ECR(Elastic Container Registry) + [VPC(Virtual Private Cloud) endpoint](https://docs.aws.amazon.com/AmazonECR/latest/userguide/vpc-endpoints.html)(`ecr.api`, `ecr.dkr`, S3 gateway endpoint) | NAT gateway를 지나지 않습니다. ECR layer는 S3에서 내려오므로 S3 gateway endpoint가 필요합니다 | 가장 먼저 할 일입니다. **I1에서 128대까지 시간이 늘지 않음을 확인**(NAT gateway 경로는 128대에서 2.8배 느림) |
| | [ECR pull through cache](https://docs.aws.amazon.com/AmazonECR/latest/userguide/pull-through-cache.html) | Docker Hub, NGC 같은 외부 이미지를 처음 한 번만 받고 이후에는 ECR에서 받습니다 | |
| **노드끼리 나눠 받기 (P2P, Peer-to-Peer)** | [Dragonfly](https://d7y.io/) | 한 노드가 받은 layer 조각을 다른 노드가 바로 가져갑니다. 노드 수가 많을수록 registry로 나가는 트래픽이 줄어듭니다 | 별도 구성 요소(scheduler, seed peer)를 운영해야 합니다 |
| | [Spegel](https://github.com/spegel-org/spegel) | 노드의 containerd 캐시를 클러스터 안 mirror로 공유합니다. 상태를 저장하지 않아 구성이 단순합니다 | README에 "API가 바뀔 수 있고 지원은 best-effort, 홈랩과 개인 사용자 중심"이라고 적혀 있습니다 |
| **미리 받아 두기** | DaemonSet으로 pre-pull, 또는 [kube-fledged](https://github.com/senthilrch/kube-fledged) | 학습 Job이 오기 전에 노드 캐시를 채웁니다. Job은 바로 시작됩니다(**I1c: 1초**) | 이미지 버전이 바뀔 때마다 다시 받아야 합니다 |
| | 이미지가 들어 있는 **EBS 스냅샷을 노드 data volume으로** 사용 ([Bottlerocket data volume](https://aws.amazon.com/blogs/containers/reduce-container-startup-time-on-amazon-eks-with-bottlerocket-data-volume/)) | 노드가 뜨는 순간 이미지가 있습니다. [EKS best practices](https://docs.aws.amazon.com/eks/latest/best-practices/aiml-performance.html)에서 권장합니다 | 스냅샷 갱신 파이프라인이 필요합니다 |
| **빨리 받기** | [SOCI(Seekable OCI) parallel pull mode](https://aws.amazon.com/blogs/containers/introducing-seekable-oci-parallel-pull-mode-for-amazon-eks/) | layer 하나를 HTTP range 요청 여러 개로 나눠 받고, 압축 해제도 병렬로 합니다. 블로그 예에서 10.7GB 이미지가 1분 53초 → 45초. 최신 EKS AL2023, Bottlerocket AMI(Amazon Machine Image)에 들어 있습니다 | 디스크가 병목이 되지 않게 EBS 1000 MiB/s, 16K IOPS 이상이나 instance store NVMe를 권장합니다 |
| | kubelet [`serializeImagePulls: false`](https://kubernetes.io/docs/concepts/containers/images/), `maxParallelImagePulls` | 한 노드에서 여러 이미지(sidecar 포함)를 동시에 받습니다 | 이미지 하나를 빨리 받게 해 주지는 않습니다 |
| | containerd 저장소를 **instance store NVMe**로 ([nodeadm](https://awslabs.github.io/amazon-eks-ami/nodeadm/) local storage RAID0) | p4d, p5 같은 GPU 인스턴스의 NVMe를 쓰면 압축 해제와 쓰기가 빨라집니다 | 노드가 내려가면 캐시가 사라집니다 |
| **늦게 받기 (lazy loading)** | [SOCI 기본 모드](https://github.com/awslabs/soci-snapshotter), [stargz-snapshotter (eStargz)](https://github.com/containerd/stargz-snapshotter), [Nydus](https://nydus.dev/) | 필요한 파일만 먼저 받아 컨테이너를 바로 시작합니다 | AWS 블로그는 AI/ML 이미지가 시작할 때 대부분의 파일을 읽어서 lazy loading의 이점이 작다고 설명합니다. 학습 이미지에는 parallel pull이나 미리 받기가 낫습니다 |

## 대규모 학습 클러스터(EKS)의 권장 순서

1. **ECR을 같은 리전에 두고 VPC endpoint를 연결합니다.** NAT gateway를 피합니다. 외부 이미지는 pull through cache로 받습니다.
2. **이미지에서 모델 가중치와 데이터를 빼고**, base layer를 표준화합니다.
3. **학습 노드 그룹에 SOCI parallel pull mode를 켜고** containerd와 SOCI 저장소를 NVMe에 둡니다.
4. 자주 쓰는 학습 이미지는 **EBS 스냅샷이나 DaemonSet으로 미리 받아 둡니다.** 학습 전용 노드 그룹이라면 효과가 가장 큽니다.
5. 노드가 수백 대이고 registry 쪽 대역폭이 계속 병목이면 **Dragonfly 같은 P2P 배포를 추가합니다.**
6. Kueue를 쓰면 `waitForPodsReady.timeout`을 실제 pull 시간에 맞춰 늘립니다. Volcano와 KAI는 Pod를 bind한 뒤의 pull 시간 때문에 Job을 evict하지는 않습니다. 다만 먼저 뜬 Pod가 GPU를 잡고 기다리는 것은 같습니다.

> [!TIP]
> 효과를 확인하려면 학습 Pod의 `Pulling` → `Pulled` 이벤트 시간(`kubectl describe pod`의 "Successfully pulled image ... in Xs")과 Kueue Workload의 `PodsReady` 시각을 함께 보면 됩니다. 노드별 pull 시간의 최댓값이 gang 시작 지연입니다.
