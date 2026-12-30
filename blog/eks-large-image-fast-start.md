# 10GB 학습 이미지, EKS 노드에서 4분 17초를 1분으로: 이미지 pull 가속 방법 17가지를 직접 재 보았습니다

[← README](../README.md) · 상세 결과와 명령어: [docs/image-pull.md](../docs/image-pull.md)

분산 학습 Job을 제출하면 GPU(Graphics Processing Unit) 노드가 뜨고, Pod가 스케줄되고, 컨테이너가 시작됩니다. 그런데 이 저장소에서 스케줄러(Kueue, Volcano, KAI)를 비교하다 보니, 학습 시작 시간을 가장 크게 좌우한 것은 스케줄러가 아니었습니다. **컨테이너 이미지를 받는 시간**이었습니다.

이 글에서는 AWS(Amazon Web Services) 블로그와 문서에 나오는 이미지 pull 가속 방법을 모아, 같은 조건에서 하나씩 켜고 직접 쟀습니다. 결과는 예상과 꽤 달랐습니다.

- **SOCI(Seekable OCI) parallel pull만 켜면 빨라지지 않았습니다.** 디스크를 같이 올려야 4.1배 빨라졌습니다.
- **P2P(Peer-to-Peer) 배포와 ECR(Elastic Container Registry) pull through cache는 노드 하나의 pull 시간을 줄이지 않았습니다.**
- **EBS(Elastic Block Store) snapshot으로 미리 받아 두면 컨테이너는 바로 뜨지만, 처음 파일을 읽을 때 느렸습니다.** Fast Snapshot Restore를 켜야 해결됐습니다.

## 왜 이미지 pull이 문제인가

gang scheduling에서는 Pod 전부가 떠야 학습이 시작됩니다.

> [!NOTE]
> **gang scheduling**: 분산 학습 Job의 Pod 여러 개를 "전부 아니면 전무"로 함께 스케줄하는 방식입니다. 일부만 뜨면 나머지를 기다리며 GPU만 잡고 있기 때문입니다.

그래서 **이미지를 가장 늦게 받은 노드 하나가 학습 시작 시간을 정합니다.** 그동안 먼저 뜬 Pod는 GPU를 잡은 채 기다립니다. AI(Artificial Intelligence)/ML(Machine Learning) 학습 이미지는 CUDA(Compute Unified Device Architecture), PyTorch, NCCL(NVIDIA Collective Communications Library)이 들어가 10GB를 넘기 쉽습니다.

비교한 스케줄러 중 이미지 다운로드를 줄여 주는 것은 없습니다. kube-scheduler의 [`ImageLocality`](https://kubernetes.io/docs/reference/scheduling/config/) 플러그인도 이미지가 있는 노드에 점수를 조금 더 줄 뿐입니다. 이 문제는 registry, 노드, 이미지 쪽에서 풀어야 합니다.

## 먼저 확인한 것: 경로 (I1)

같은 10.2GB 이미지(AWS Deep Learning Containers의 `pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`)를 이미지가 없는 새 노드 8~128대가 동시에 받게 했습니다. 노드는 m5.xlarge + gp3 80GB입니다.

| 노드 수 | public ECR + NAT gateway | private ECR + VPC endpoint |
|---|---|---|
| 8 | 281s | 279s |
| 32 | 498s | 282s |
| 128 | **789s** | **279s** |

> [!NOTE]
> - **NAT(Network Address Translation) gateway**: private subnet의 노드가 인터넷으로 나갈 때 거치는 관리형 장치입니다. `public.ecr.aws` 같은 외부 registry는 이 경로로 받습니다.
> - **VPC(Virtual Private Cloud) endpoint**: VPC 안에서 AWS 서비스로 바로 가는 사설 연결입니다. ECR은 `ecr.api`, `ecr.dkr` interface endpoint와, layer가 실제로 저장된 S3로 가는 S3 gateway endpoint가 필요합니다. public ECR용 endpoint는 없어서 이미지를 private ECR로 복사해야 합니다.

NAT gateway 경로는 32대부터 늘어나 128대에서 13분이 걸렸습니다. VPC endpoint 경로는 128대까지 그대로였습니다. 그래서 **첫 번째 할 일은 private ECR + VPC endpoint입니다.**

그런데 VPC endpoint 경로에서도 노드 하나가 약 275초보다 빨라지지 않았습니다. 이 값은 네트워크가 아니라 노드 안에서 정해집니다. layer를 받아 압축을 풀고 디스크에 쓰는 과정입니다. 그래서 이 275초를 줄이는 방법들을 하나씩 재 보았습니다.

## 방법별로 직접 재 보기 (I2)

조건은 다음과 같습니다.
- 이미지: [I1](../docs/test-scenarios.md#i1)과 같은 10.2GB 이미지를 private ECR에 복사해 VPC endpoint로 받았습니다.
- 노드: 방법마다 **새 노드 1대**(P2P는 2대)를 띄웠습니다. 모두 AZ(Availability Zone) 2a의 **m6i.xlarge**(vCPU 4, 16GiB)이고, 디스크는 gp3 80GB 기본값(3000 IOPS(Input/Output Operations Per Second), 125 MiB/s)입니다.
  - AMI(Amazon Machine Image)는 EKS(Elastic Kubernetes Service) 최적화 AL2023(Amazon Linux 2023)과 Bottlerocket입니다.
  - m5.xlarge가 아니라 m6i.xlarge를 쓴 이유가 있습니다. m5.xlarge는 instance의 EBS 대역폭이 기본 143.75 MB/s(최대 593.75 MB/s)라서, gp3를 1000 MiB/s로 올려도 instance 쪽에서 막힙니다.
- 측정값: Pod 생성부터 컨테이너 시작까지 걸린 시간입니다.

### 결과

| 방법 | 결과 | 기준 대비 |
|---|---|---|
| **기준: gp3 기본값** | **257s** | |
| 디스크: gp3 1000 MiB/s, 16000 IOPS | 148s | 1.7배 |
| 디스크: m6id.xlarge instance store NVMe(Non-Volatile Memory Express) RAID0 | 195s | 1.3배 |
| SOCI parallel pull + gp3 기본값 | 277s | 효과 없음 |
| **SOCI parallel pull + gp3 1000 MiB/s** | **62s** | **4.1배** |
| SOCI parallel pull + NVMe RAID0 | 201s | 1.3배 |
| ECR pull through cache: miss / hit | 255s / 264s | 효과 없음 |
| Spegel(P2P): 첫 노드 / 둘째 노드 | 260s / 254s | 효과 없음 |
| Dragonfly(P2P): 첫 노드 / 둘째 노드 | 363s / 428s | 느려짐 |
| Bottlerocket(캐시 없음) | 230s | 1.1배 |
| DaemonSet pre-pull | 노드가 들어온 뒤 270s 동안 받고, 그다음 학습 Pod는 0s | |
| Bottlerocket + 이미지가 든 EBS snapshot | 컨테이너 5s, 처음 `import torch` 75s | |
| 위 + Fast Snapshot Restore | 컨테이너 0s, 처음 `import torch` 6.2s | |
| SOCI lazy loading | 컨테이너 10s, 처음 `import torch` 17s | |
| slim image(압축 3.07GB) | 67s | 3.8배 |

참고로 이미지를 다 받은 노드에서는 `import torch`가 2.1초였습니다.

## 알게 된 것

### 1. 노드 하나에서는 디스크가 병목입니다

> [!NOTE]
> **SOCI parallel pull mode**: AWS가 만든 containerd snapshotter([soci-snapshotter](https://github.com/awslabs/soci-snapshotter))의 모드입니다. layer 하나를 HTTP range 요청 여러 개로 나눠 받고, 압축 해제도 병렬로 합니다. EKS AL2023 AMI에 들어 있고, nodeadm 설정 `featureGates.FastImagePull: true`로 켭니다.

SOCI parallel pull만 켜면 277초로 기준(257초)보다 오히려 조금 느렸습니다. gp3 기본값 125 MiB/s에서는 받는 속도를 올려도 디스크에 쓰는 속도가 그대로이기 때문입니다. 디스크만 1000 MiB/s로 올리면 148초였습니다. **둘을 함께 쓰면 62초**로 4.1배 빨라졌습니다. [AWS 블로그](https://aws.amazon.com/blogs/containers/introducing-seekable-oci-parallel-pull-mode-for-amazon-eks/)가 EBS 1000 MiB/s, 16K IOPS 이상을 함께 권장하는 이유입니다.

왜 둘을 함께 올려야 하는지는 pull을 단계별로 나눠 재 보면 보입니다([I3](../docs/test-scenarios.md#i3), EC2 m6i.xlarge에서 `ctr`로 같은 이미지를 받음).

| 단계 | gp3 125 MiB/s | gp3 1000 MiB/s |
|---|---|---|
| 네트워크만(압축 10.21GB) | 62.7초 | 62.0초 |
| 다운로드 + 저장(압축 blob 쓰기) | **77.6초** | 66.6초 |
| 압축 해제만(gzip, CPU 코어 1개) | 132.1초 | 132.5초 |
| 디스크 쓰기만(압축을 푼 20GB) | **151.6초** | 62.7초 |
| unpack(압축 해제 + 쓰기) | **210.5초** | **171.9초** |

gp3 기본값에서는 압축 blob 10GB와 압축을 푼 20GB, 모두 30GB를 125 MiB/s로 써야 해서 디스크가 모든 단계를 막습니다. 디스크를 1000 MiB/s로 올리면 이번에는 layer를 코어 하나로 차례로 푸는 gzip(132초)이 막습니다. SOCI parallel pull은 layer 여러 개를 동시에 풀기 때문에, 둘을 함께 쓰면 남는 것은 네트워크 시간(62초)뿐입니다. [I2](../docs/test-scenarios.md#i2)의 62초가 네트워크만 잰 62초와 같은 것은 이렇게 설명됩니다(값을 맞춰 본 해석입니다). 자세한 내용은 [image-pull.md](../docs/image-pull.md#단계별-시간-i3)에 있습니다.

eksctl managed node group 설정은 이렇게 짧습니다.

```yaml
volumeType: gp3
volumeIOPS: 16000
volumeThroughput: 1000
overrideBootstrapCommand: |
  apiVersion: node.eks.aws/v1alpha1
  kind: NodeConfig
  spec:
    featureGates:
      FastImagePull: true      # vCPU 4개, 메모리 7GiB 이상인 노드에서만 켜진다
```

예상과 다른 결과도 있었습니다. m6id.xlarge의 instance store NVMe는 gp3 1000 MiB/s보다 느렸습니다(195초). xlarge의 instance store는 237GB 한 개라 쓰기 성능이 작은 것으로 보입니다(추정, 디스크 단독 측정은 하지 않았습니다). p5처럼 NVMe가 여러 개인 GPU 인스턴스는 다를 수 있으니 직접 재 봐야 합니다.

### 2. "어디서 받느냐"를 바꾸는 방법은 노드 하나를 빠르게 하지 않습니다

ECR pull through cache, Spegel, Dragonfly는 모두 이미지를 가져오는 곳을 바꿉니다. 노드 안에서 압축을 풀고 디스크에 쓰는 시간은 그대로입니다.
- **Spegel**: 둘째 노드의 metric이 `spegel_mirror_requests_total{cache="hit"} 46`이었습니다. layer 46개를 모두 첫 노드에서 받았는데도 254초였습니다.
- **Dragonfly**: registry(ECR)에서는 seed peer만 10.4GB를 받았고, 두 노드는 모두 peer에서 받았습니다. 그런데 받은 조각을 dfdaemon이 노드 디스크에 한 번 더 써서 더 느렸습니다.
- **ECR pull through cache**: 시간은 그대로였습니다. 다만 외부 registry 이미지를 VPC endpoint 경로로 받을 수 있게 해 줍니다.
  - 노드 역할에 `ecr:CreateRepository` 권한이 필요합니다. eksctl 기본 노드 역할의 `AmazonEC2ContainerRegistryPullOnly`에는 이 권한이 없습니다.

> [!NOTE]
> **ECR pull through cache**는 Amazon ECR private registry가 제공하는 기능입니다([문서](https://docs.aws.amazon.com/AmazonECR/latest/userguide/pull-through-cache.html)). 외부 registry(upstream)의 이미지를 내 private registry에 캐시해 둡니다.
> - **설정:** "prefix → upstream registry" 규칙(pull through cache rule)을 만듭니다. 예를 들어 `ecr-public` → `public.ecr.aws` 규칙을 만들면 됩니다.
> - **사용:** 이미지를 `<account>.dkr.ecr.<region>.amazonaws.com/ecr-public/<원래 경로>:<tag>`로 받습니다.
>   - 처음 받을 때 ECR이 upstream에서 이미지를 가져와 repository를 자동으로 만들고 캐시합니다.
>   - 그다음부터는 ECR에서 바로 받습니다.
>   - 같은 tag는 최소 24시간에 한 번 upstream에서 새 버전이 있는지 확인합니다.
> - **지원하는 upstream:**
>   - 인증이 필요 없는 곳: Amazon ECR Public, Kubernetes container image registry, Quay
>   - AWS Secrets Manager에 인증 정보를 넣어야 하는 곳: Docker Hub, Microsoft Azure Container Registry, GitHub Container Registry, GitLab Container Registry, Chainguard Registry
>   - 다른 계정의 Amazon ECR: IAM(Identity and Access Management) role이 필요합니다.
> - **주의:** 문서에는 interface VPC endpoint만 쓰는 환경이어도 **첫 pull에는 인터넷 경로가 필요할 수 있다**고 되어 있습니다. 이번 측정 클러스터에는 NAT gateway가 있었습니다.
>
> 그래서 "외부 이미지를 처음 한 번만 받고, 이후에는 같은 리전 ECR에서 VPC endpoint로 받는" 구성을 만드는 데 씁니다. pull 속도 자체를 올려 주는 기능은 아닙니다.

이 방법들의 효과는 [I1](../docs/test-scenarios.md#i1)의 NAT gateway 128대(789초)처럼 **registry나 네트워크가 병목일 때** 나타납니다. 노드 수백 대가 같은 이미지를 받는 클러스터라면 registry로 나가는 양을 크게 줄여 줍니다. 이번에는 그 규모로 재지 않았습니다.

### 3. 미리 받아 두면 빠르지만, 언제 받느냐가 중요합니다

**DaemonSet pre-pull**은 노드가 Ready가 된 1초 뒤부터 받기 시작했습니다. 다 받은 뒤에는 학습 Pod가 0초 만에 떴습니다. 하지만 받는 데 걸리는 270초 자체는 그대로입니다. 오토스케일링으로 추가된 노드에 학습 Job이 바로 배정되면 이미지 다운로드가 아직 진행 중일 수 있습니다.

**EBS snapshot data volume**(Bottlerocket)은 노드가 뜨는 순간 이미 이미지가 있습니다. 컨테이너는 5초 만에 떴습니다. 그런데 처음 `import torch`가 **75초**나 걸렸습니다.

> [!NOTE]
> **EBS snapshot에서 만든 volume의 lazy loading**: snapshot에서 만든 volume은 블록을 처음 읽을 때 S3에서 가져옵니다([EBS 문서](https://docs.aws.amazon.com/ebs/latest/userguide/initalize-volume.html)). 그래서 "이미지는 있는데 첫 읽기가 느린" 상태가 됩니다.

이를 피하는 방법은 두 가지입니다.
- **volume initialization rate**(`VolumeInitializationRate`)를 launch template에 넣었지만, **EKS managed node group이 launch template을 복사하면서 이 값을 뺐습니다.** EKS가 만든 launch template에 이 값이 없었고, volume은 `InitializationType: default`였습니다.
- **Fast Snapshot Restore(FSR)**를 켜자 컨테이너 0초, 처음 `import torch` 6.2초로 다 받은 노드(2.1초)에 가까워졌습니다.

FSR은 서울 리전에서 snapshot × AZ마다 **DSU-hour(Data Services Unit-Hour)당 $0.855**이고 최소 1시간을 냅니다. 계속 켜 두면 snapshot 1개, AZ 3개에 한 달 약 $1,872입니다. 다행히 FSR은 **volume을 만드는 순간에만** 쓰입니다. 그래서 노드를 띄우기 전에 켜고, data volume이 다 만들어지면 바로 꺼도 됩니다. 이렇게 쓰면 대개 최소 과금인 약 $0.86만 냅니다.

주의할 점이 두 가지 있었습니다.
- FSR이 `enabled`가 된 23초 뒤에 만든 volume에는 FSR이 적용되지 않았습니다(`FastRestored` 값 없음). 몇 분 더 기다린 뒤 만든 volume은 `FastRestored: True`였습니다.
- AZ마다 한 번에 빠르게 만들 수 있는 volume 수에 제한(volume creation credit)이 있습니다. 80GiB snapshot이면 최대 10개이고, 한 시간에 10개씩 다시 찹니다. **켠 직후에는 0개에서 시작**하므로 켜자마자 노드를 띄우면 FSR이 적용되지 않습니다.

```bash
aws ec2 enable-fast-snapshot-restores --availability-zones ap-northeast-2a --source-snapshot-ids $SNAP
# enabled가 된 뒤 몇 분 기다리고 node group을 늘린다
aws ec2 describe-volumes --filters Name=snapshot-id,Values=$SNAP --query 'Volumes[].[VolumeId,FastRestored]'
aws ec2 disable-fast-snapshot-restores --availability-zones ap-northeast-2a --source-snapshot-ids $SNAP
```

### 4. lazy loading은 학습 이미지에서 이득이 작습니다

SOCI index(index manifest v2)를 붙인 이미지는 컨테이너가 10초 만에 떴습니다. 필요한 파일만 먼저 받기 때문입니다. 하지만 처음 `import torch`가 17초였습니다(다 받은 노드는 2.1초). 학습은 시작하자마자 PyTorch와 CUDA 라이브러리 대부분을 읽으므로, 실제 이득은 이 측정보다 작습니다.

SOCI index는 EKS AL2023 노드에 이미 들어 있는 `soci` CLI(Command Line Interface)로 만들 수 있었습니다. 10.2GB 이미지 변환에 208초 걸렸습니다.

### 5. 가장 확실한 것은 이미지를 작게 만드는 것입니다

`python:3.11-slim`에 PyTorch 2.5.1(CUDA 12.4) wheel만 넣은 이미지는 압축 3.07GB였고 67초에 떴습니다. 받는 양 자체가 줄어서 디스크 병목도 같이 줄어듭니다. 다만 DLC(Deep Learning Containers)에는 EFA(Elastic Fabric Adapter), NCCL, OpenMPI 같은 multi-node 학습용 구성 요소가 들어 있습니다. 이걸 빼면 직접 다시 넣어야 합니다.

모델 weight도 이미지에서 빼는 게 좋습니다. 10 GiB weight를 노드 1대에서 읽어 봤습니다.

| 방법 | 시간 |
|---|---|
| `aws s3 cp`로 노드 디스크(gp3 기본값)에 받기 | 68s |
| [Mountpoint for Amazon S3 CSI(Container Storage Interface) driver](https://github.com/awslabs/mountpoint-s3-csi-driver)로 바로 읽기 | **9s** |
| FSx for Lustre SCRATCH_2 1.2 TiB(S3 연결): 첫 읽기 / 다음 읽기 | 63s / 18s |

Mountpoint는 노드 디스크를 거치지 않아 네트워크 속도(약 1.1 GiB/s)에 가깝게 읽었습니다. FSx for Lustre를 만들 때는 버전을 꼭 주어야 합니다. 버전 없이 만들면 Lustre 2.10이 되는데, 이 버전은 AL2023 노드에서 마운트되지 않았습니다. `--file-system-type-version 2.15`로 다시 만들자 바로 마운트됐습니다.

## 그래서 어떻게 하면 되나

1. **ECR을 같은 리전에 두고 VPC endpoint를 연결합니다.** 외부 이미지는 pull through cache로 받습니다. 노드 수가 많아져도 시간이 늘지 않습니다([I1](../docs/test-scenarios.md#i1)).
2. **이미지를 작게 만들고 모델 weight는 S3(Mountpoint)나 FSx for Lustre로 뺍니다.** 효과가 가장 확실합니다.
3. **SOCI parallel pull을 켜고 디스크를 함께 올립니다.** 둘 중 하나만 하면 효과가 없거나 작습니다.
4. **학습 전용 노드 그룹이면 EBS snapshot + FSR로 미리 받아 둡니다.** FSR은 노드를 띄울 때만 켰다가 끕니다.
5. **노드가 수백 대이고 registry가 병목이면 P2P(Spegel, Dragonfly)를 더합니다.** 노드 하나는 빨라지지 않고, registry로 나가는 양이 줄어듭니다.
6. Kueue를 쓰면 `waitForPodsReady.timeout`을 가장 느린 노드의 pull 시간보다 길게 잡습니다. 이 저장소의 테스트 설정(2분)은 이번 이미지에 비해 짧습니다.

## 측정 방법과 재현

- 노드 group 설정: [infra/nodegroup-i2.yaml](../infra/nodegroup-i2.yaml) (방법별 node group 1대씩, NodeConfig 포함)
- 측정 스크립트: [scripts/i1-image-pull.sh](../scripts/i1-image-pull.sh) `measure` 모드. Pod를 `nodeName`으로 노드에 바로 놓아 스케줄러 영향을 뺐습니다.
- 노드 설정 확인: [scripts/i2-node-check.sh](../scripts/i2-node-check.sh)
- SOCI index 만들기: [scripts/i2-soci-convert.sh](../scripts/i2-soci-convert.sh)
- Spegel·Dragonfly·DaemonSet·weight manifest: [manifests/i2/](../manifests/i2/)
- 방법별 명령어 전체: [docs/image-pull.md](../docs/image-pull.md#명령어)
- 원본 로그: [results/i2-pull-methods/](../results/i2-pull-methods/)

측정은 2026-12-29에 서울 리전(ap-northeast-2)에서 했고, 측정 뒤 모든 리소스를 지웠습니다. 노드 1~2대로 잰 값이라 대규모 동시 pull에서는 결과가 다를 수 있습니다.

## 참고자료

- [Introducing Seekable OCI Parallel Pull mode for Amazon EKS](https://aws.amazon.com/blogs/containers/introducing-seekable-oci-parallel-pull-mode-for-amazon-eks/)
- [Reduce container startup time on Amazon EKS with Bottlerocket data volume](https://aws.amazon.com/blogs/containers/reduce-container-startup-time-on-amazon-eks-with-bottlerocket-data-volume/) ([일본어](https://aws.amazon.com/jp/blogs/news/reduce-container-startup-time-on-amazon-eks-with-bottlerocket-data-volume/))
- [Efficient image and model caching strategies for AI/ML and generative AI workloads on Amazon EKS](https://aws.amazon.com/blogs/containers/efficient-image-and-model-caching-strategies-for-ai-ml-and-generative-ai-workloads-on-amazon-eks/)
- [Start Pods faster by prefetching images](https://aws.amazon.com/blogs/containers/start-pods-faster-by-prefetching-images/)
- [Under the hood: Lazy Loading Container Images with Seekable OCI and AWS Fargate](https://aws.amazon.com/blogs/containers/under-the-hood-lazy-loading-container-images-with-seekable-oci-and-aws-fargate/)
- [EKS best practices: AI/ML 성능](https://docs.aws.amazon.com/eks/latest/best-practices/aiml-performance.html)
- [EBS Fast Snapshot Restore](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-fast-snapshot-restore.html)
- 전체 목록: [docs/image-pull.md 참고자료](../docs/image-pull.md#참고자료)
