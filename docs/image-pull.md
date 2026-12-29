# 대규모 분산 학습의 빠른 시작: 컨테이너 이미지 다운로드

[← README](../README.md)

> [!WARNING]
> 이 문서는 공식 문서와 AWS(Amazon Web Services) 블로그를 바탕으로 정리했습니다. 이 저장소에서 직접 측정한 결과는 아닙니다.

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
| **가까운 곳에서 받기** | 같은 리전의 Amazon ECR(Elastic Container Registry) + [VPC(Virtual Private Cloud) endpoint](https://docs.aws.amazon.com/AmazonECR/latest/userguide/vpc-endpoints.html)(`ecr.api`, `ecr.dkr`, S3 gateway endpoint) | NAT gateway를 지나지 않습니다. ECR layer는 S3에서 내려오므로 S3 gateway endpoint가 필요합니다 | 가장 먼저 할 일입니다 |
| | [ECR pull through cache](https://docs.aws.amazon.com/AmazonECR/latest/userguide/pull-through-cache.html) | Docker Hub, NGC 같은 외부 이미지를 처음 한 번만 받고 이후에는 ECR에서 받습니다 | |
| **노드끼리 나눠 받기 (P2P, Peer-to-Peer)** | [Dragonfly](https://d7y.io/) | 한 노드가 받은 layer 조각을 다른 노드가 바로 가져갑니다. 노드 수가 많을수록 registry로 나가는 트래픽이 줄어듭니다 | 별도 구성 요소(scheduler, seed peer)를 운영해야 합니다 |
| | [Spegel](https://github.com/spegel-org/spegel) | 노드의 containerd 캐시를 클러스터 안 mirror로 공유합니다. 상태를 저장하지 않아 구성이 단순합니다 | README에 "API가 바뀔 수 있고 지원은 best-effort, 홈랩과 개인 사용자 중심"이라고 적혀 있습니다 |
| **미리 받아 두기** | DaemonSet으로 pre-pull, 또는 [kube-fledged](https://github.com/senthilrch/kube-fledged) | 학습 Job이 오기 전에 노드 캐시를 채웁니다. Job은 바로 시작됩니다 | 이미지 버전이 바뀔 때마다 다시 받아야 합니다 |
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
