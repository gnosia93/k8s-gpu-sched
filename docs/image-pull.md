# 대규모 분산 학습의 빠른 시작: 컨테이너 이미지 다운로드

[← README](../README.md)

> [!NOTE]
> "측정 결과([I1](test-scenarios.md#i1))"와 "방법별 측정([I2](test-scenarios.md#i2))"은 이 저장소에서 직접 잰 값입니다. "해결 방법" 표는 공식 문서와 AWS(Amazon Web Services) 블로그를 바탕으로 정리했고, 표의 방법은 kube-fledged, stargz-snapshotter, Nydus를 빼고 모두 [I2](test-scenarios.md#i2)에서 노드 1대(P2P는 2대)로 직접 쟀습니다. 측정값은 표의 "[I2](test-scenarios.md#i2)" 열에 있습니다.

## 측정 결과 (I1)

조건
- 이미지: `pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`(AWS Deep Learning Containers), **압축 10.2GB**
- 노드: m5.xlarge, gp3 EBS(Elastic Block Store) 80GB(3000 IOPS(Input/Output Operations Per Second), 125 MiB/s), EKS(Elastic Kubernetes Service) AL2023(Amazon Linux 2023) 기본 containerd(SOCI(Seekable OCI) 설정 안 함), AZ(Availability Zone) 2a/2b/2d에 고르게
- 단계마다 node group을 0대로 줄였다가 다시 늘렸습니다. 그래서 **모든 노드가 이미지를 처음 받는(cold) 상태**에서 쟀습니다. Pod는 `nodeName`으로 바로 놓아 스케줄러 영향을 뺐습니다.
- 경로 두 가지
  - **NAT(Network Address Translation) gateway:** public ECR(Elastic Container Registry, `public.ecr.aws`) → 인터넷 → NAT gateway 1개(AZ 2a) → 노드
  - **VPC(Virtual Private Cloud) endpoint:** 같은 이미지를 private ECR에 복사 → `ecr.api`·`ecr.dkr` interface endpoint + S3 gateway endpoint → 노드. public ECR용 VPC endpoint는 없어서 private ECR로 옮겨야 합니다.

이미지가 없는 새 노드 N대에 Pod를 하나씩 놓고 모든 노드가 동시에 받게 했습니다.

- **p50 / p90**: Pod마다 "Pod 생성 → 컨테이너 시작"을 재서 50번째·90번째 백분위수를 적었습니다. p50은 보통 노드 하나, p90은 느린 쪽 노드의 시간입니다.
- **gang 전체**: 첫 Pod 생성부터 **가장 늦은** Pod의 컨테이너가 Running이 될 때까지입니다. 분산 학습이 실제로 기다리는 시간입니다.
- 모두 Pod를 만든 시각부터 잰 경과 시간이고 더하는 값이 아닙니다. Pod는 스케줄러를 거치지 않고 `nodeName`으로 바로 놓았으므로 시간은 거의 다 이미지 pull입니다. 끝 시각은 `containerStatuses[].state.running.startedAt`입니다(readiness probe 없음).
- 예: 8대, VPC endpoint의 p50 276s와 gang 전체 279s는 "Pod 8개 중 가운데 값이 276초, 8개가 모두 뜨기까지(거의 최댓값) 279초"라는 뜻입니다.
- **스케줄링 시간은 들어 있지 않습니다.** 노드 배정은 `nodeName`으로 거의 0초이고, 시간은 대부분 이미지를 받아 압축을 풀고 디스크에 쓰는 시간입니다. 실제 학습 Job이라면 이 앞에 스케줄링 시간(Kueue admission, kube-scheduler나 Volcano·KAI의 bind)이 더해집니다.
- Pod 하나에 찍히는 event(`Pulling`, `Pulled`, `Created`, `Started`)와 status 시각(`creationTimestamp`, `startedAt`)의 실제 샘플: [event-sample.md](../results/i1-image-pull/event-sample.md)

| 노드 수 | NAT gateway<br>p50 | NAT gateway<br>p90 | NAT gateway<br>**gang 전체** | VPC endpoint<br>p50 | VPC endpoint<br>p90 | VPC endpoint<br>**gang 전체** |
|---|---|---|---|---|---|---|
| 8 | 279s | 279s | **281s** | 276s | 278s | **279s** |
| 16 | 278s | 281s | **284s** | 275s | 277s | **277s** |
| 32 | 294s | 360s | **498s** | 275s | 278s | **282s** |
| 64 | 346s | 437s | **712s** | 274s | 276s | **279s** |
| 128 | 456s | 625s | **789s** | 273s | 276s | **279s** |

- **NAT gateway 경로는 32대부터 늘어집니다.** 128대에서는 gang 시작 시간이 789초(13분)였고, 노드당 평균 속도는 약 22MB/s까지 떨어졌습니다. 전체 합계는 약 2.8GB/s(22Gbps)로 NAT gateway 상한(100Gbps)보다 훨씬 낮았습니다. 그래서 NAT gateway 공인 IP **하나**로 몰리는 요청을 public ECR이나 그 앞단이 제한하는 것으로 보입니다(추정).
- **VPC endpoint 경로는 128대까지 그대로입니다.** 노드 수와 관계없이 gang 시작 시간이 277~282초였습니다.
- **노드 하나의 상한은 약 275초(10.2GB, 약 37MB/s)입니다.** 경로와 노드 수에 상관없이 같습니다. 이 값은 노드 안에서 정해집니다. layer를 받아 압축을 풀고 gp3 디스크(125 MiB/s)에 쓰는 과정입니다. 이보다 빠르게 하려면 SOCI parallel pull, 더 빠른 디스크(instance store NVMe(Non-Volatile Memory Express), gp3 throughput 상향), 미리 받아 두기가 필요합니다.
- **미리 받아 두면 1초 안에 시작합니다**([I1c](test-scenarios.md#i1c)).
- **노드 1대만 받을 때([I1a](test-scenarios.md#i1a))** 는 8.5GB 이미지로 219~221초였습니다. 한 노드(ip-192-168-100-32)만 296초였는데, 같은 노드가 두 번 모두 느렸습니다. 다른 테스트 Pod가 함께 돌던 기존 노드라서 그런 것으로 보입니다(원인 미확인). 처음 8대 측정([I1b](test-scenarios.md#i1b), 기존 노드)이 377초로 느렸던 것도 같은 이유입니다. 새 노드로 다시 재니 281초였습니다.
- **Kueue `waitForPodsReady.timeout`은 2분이면 모자랍니다.** 이 이미지는 cold 노드에서 최소 4.5분이 걸립니다. NAT gateway 경로 128대에서는 13분이었습니다.

로그: [NAT gateway 16~128대, 8대](../results/i1-image-pull/i1-image-pull-scale.md) · [VPC endpoint 8~128대](../results/i1-image-pull/i1-image-pull-scale-vpce.md) · [노드 1대, 미리 받아 둔 경우](../results/i1-image-pull/i1-image-pull-cold.md) · [첫 측정](../results/i1-image-pull/i1-image-pull-run1.md) · 스크립트 [i1-image-pull.sh](../scripts/i1-image-pull.sh), [vpc-endpoints-ecr.sh](../infra/vpc-endpoints-ecr.sh)

> [!NOTE]
> - ECR interface endpoint는 서울에서 AZ 2a/2b/2c만 지원합니다(2d 없음). 2d 노드는 DNS(Domain Name System)로 다른 AZ의 endpoint에 연결됩니다. 이 연결로는 작은 API 요청만 오가고, layer는 S3 gateway endpoint로 받습니다. 그래도 2d 노드가 느리지 않았습니다.
> - 노드 containerd에서 이미지를 `ctr images rm`으로 지워도 content가 남아 다시 받는 데 1초가 걸렸습니다(무효로 처리한 2회차). cold 측정에는 새 노드나 한 번도 받지 않은 이미지를 써야 합니다.

## 방법별 측정 (I2)

아래 "해결 방법" 표의 방법을 하나씩 켜고, **새 노드 1대**(P2P는 2대)에서 같은 이미지를 받았습니다.

조건
- 이미지: [I1](test-scenarios.md#i1)과 같은 `pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`(압축 10.2GB)를 private ECR(`i2/pytorch-training`)에 복사했습니다. 경로는 VPC endpoint입니다.
- 노드: 모두 AZ 2a. 기본은 **m6i.xlarge**(vCPU 4, 16GiB), gp3 80GB 기본값(3000 IOPS, 125 MiB/s)입니다.
  - AMI(Amazon Machine Image)는 EKS AL2023 2023.12.20261219(containerd 2.3.7, soci-snapshotter 0.16.1)와 Bottlerocket(Kubernetes 1.35)을 썼습니다.
  - m5.xlarge는 [EBS 대역폭](https://docs.aws.amazon.com/ec2/latest/instancetypes/gp.html#gp_storage-ebs)이 기본 143.75 MB/s(최대 593.75 MB/s)라서, gp3를 1000 MiB/s로 올려도 instance가 막습니다. 그래서 디스크 비교는 m6i.xlarge(기본 156.25, 최대 1,250 MB/s)와 m6id.xlarge(+ NVMe instance store 237GB)로 했습니다.
- 값은 Pod별 "Pod 생성 → 컨테이너 시작" 시간입니다. kubelet의 pull 시간보다 1초 안팎 깁니다.

### 결과

| # | 방법 | 결과 | 기준(2) 대비 |
|---|---|---|---|
| 1 | 기준: m5.xlarge, gp3 기본값 ([I1](test-scenarios.md#i1)과 같은 노드) | 270s | |
| 2 | **기준: m6i.xlarge, gp3 기본값** | **257s** | |
| 3 | 디스크: gp3 throughput 1000 MiB/s, 16000 IOPS | 148s | 1.7배 빠름 |
| 4 | 디스크: m6id.xlarge instance store NVMe RAID0 | 195s | 1.3배 빠름 |
| 5 | SOCI parallel pull + gp3 기본값 | 277s | 빨라지지 않음 |
| 6 | **SOCI parallel pull + gp3 1000 MiB/s, 16000 IOPS** | **62s** | **4.1배 빠름** |
| 7 | SOCI parallel pull + m6id.xlarge NVMe RAID0 | 201s | 1.3배 빠름 |
| 8, 9 | kubelet `serializeImagePulls` true / false (큰 이미지 2개) | [아래 표](#kubelet-병렬-pull) | 한 Pod 안에서는 차이 없음 |
| 10 | ECR pull through cache: 캐시 miss / hit | 255s / 264s | 빨라지지 않음 |
| 11 | DaemonSet pre-pull | 노드가 들어온 뒤 270초 동안 받고, 그 뒤 학습 Pod는 **0~1s** | |
| 12 | Spegel: 첫 노드 / 둘째 노드 | 260s / 254s | 빨라지지 않음(둘째 노드는 layer 46개를 모두 첫 노드에서 받음) |
| 13 | Dragonfly: 첫 노드 / 둘째 노드 | 363s / 428s | 느려짐(둘째 노드는 10.4GB를 모두 peer에서 받음) |
| 14 | Bottlerocket(캐시 없음) | 230s | 1.1배 빠름 |
| 14b | Bottlerocket + 이미지가 든 EBS snapshot data volume | **5s**, 그러나 처음 `import torch`가 75.3s(다 받은 노드는 2.1s) | |
| 14c | 14b + [Fast Snapshot Restore](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-fast-snapshot-restore.html)(AZ 2a) | **0s**, 처음 `import torch` 6.2s | |
| 15 | SOCI lazy loading(SOCI index manifest v2) | **10s**, 처음 `import torch`가 17.1s(다 받은 노드는 2.1s) | |
| 16 | slim image(`python:3.11-slim` + torch 2.5.1 cu124 wheel, 압축 3.07GB) | 67s | 3.8배 빠름 |
| 17 | 모델 weight 10 GiB를 S3에서 읽기 | [아래 표](#모델-weight를-이미지-밖에-두기) | |

해석
- **노드 하나에서는 디스크가 병목입니다.** gp3 기본값(125 MiB/s)에서는 SOCI parallel pull을 켜도 빨라지지 않았습니다(277s). 디스크만 올리면 1.7배(148s)였고, **SOCI parallel pull과 gp3 1000 MiB/s를 함께 쓰면 4.1배(62s)** 였습니다. AWS 블로그가 두 가지를 함께 권장하는 이유입니다.
- **m6id.xlarge의 NVMe는 gp3 1000 MiB/s보다 느렸습니다**(195s, SOCI와 함께 201s). xlarge의 instance store는 237GB 한 개라 쓰기 성능이 작은 것으로 보입니다(추정, 디스크 단독 측정은 하지 않음). p5처럼 NVMe가 여러 개인 GPU 인스턴스는 다를 수 있습니다.
- **ECR pull through cache, Spegel, Dragonfly는 노드 하나의 시간을 줄이지 않습니다.** 셋 다 "어디에서 받느냐"를 바꿀 뿐이고, 노드 안에서 압축을 풀고 디스크에 쓰는 시간은 그대로입니다. 효과는 registry나 NAT gateway가 병목일 때 나타납니다. [I1](test-scenarios.md#i1)의 NAT gateway 경로 128대(789s)가 그런 경우입니다. 이번에는 그 규모로 재지 않았습니다.
  - Spegel: 둘째 노드의 Spegel metric이 `spegel_mirror_requests_total{cache="hit"} 46`이었습니다. layer 46개를 모두 첫 노드에서 받았습니다.
  - Dragonfly: ECR에서는 seed peer만 10.4GB를 받았습니다(`BACK_TO_SOURCE`). 두 노드는 각각 10.4GB를 모두 peer에서 받았습니다(`REMOTE_PEER`). 대신 dfdaemon이 받은 조각을 자기 저장소(노드 디스크)에 한 번 더 써서 더 느렸습니다.
- **미리 받아 두는 방법(11, 14b)은 학습 Pod 시작을 0~5초로 줄입니다.**
  - DaemonSet은 노드가 들어오자마자(1초 뒤) 받기 시작했습니다. 그래도 받는 데 걸리는 시간(270s)은 그대로입니다. 노드가 들어오고 바로 학습 Job이 오면 효과가 없습니다.
  - EBS snapshot은 노드가 뜰 때 이미 이미지가 있습니다. 하지만 snapshot에서 만든 volume은 블록을 처음 읽을 때 S3에서 가져옵니다([EBS 문서](https://docs.aws.amazon.com/ebs/latest/userguide/initalize-volume.html)). 그래서 처음 `import torch`가 75초였습니다.
  - launch template에 `VolumeInitializationRate: 300`을 넣었지만 **EKS managed node group은 launch template을 복사하면서 이 값을 뺐습니다**(EKS가 만든 launch template에 없음, volume `InitializationType: default`). 그래서 Fast Snapshot Restore(FSR)를 켜고 다시 쟀습니다(14c). **컨테이너 0s, 첫 `import torch` 6.2s**로, 다 받은 노드(2.1s)에 가까웠습니다. 단, FSR이 `enabled`가 된 직후(23초 뒤)에 만든 volume에는 FSR이 적용되지 않았습니다(`FastRestored` 값 없음, 38.4s). 몇 분 뒤 다시 만든 volume은 `FastRestored: True`였습니다. 비용과 켜고 끄는 시점은 [아래](#fast-snapshot-restore-비용과-켜고-끄는-시점)에 정리했습니다.
- **SOCI lazy loading은 컨테이너를 10초 만에 띄우지만, 파일을 처음 읽을 때 느립니다**(`import torch` 17.1s vs 2.1s). 컨테이너가 뜬 뒤 백그라운드로 나머지를 받습니다(노드의 `/var/lib/soci-snapshotter-grpc`가 22GB까지 참). 학습은 시작하자마자 대부분의 파일을 읽으므로 실제 이득은 이 측정보다 작습니다.
  - 10MiB보다 작은 layer 29개는 index를 만들지 않아 처음에 그냥 받습니다(`min-layer-size` 기본값).
- **slim image는 효과가 가장 확실합니다**(10.2GB → 3.07GB, 257s → 67s). 다만 DLC(Deep Learning Containers)에는 EFA(Elastic Fabric Adapter), NCCL(NVIDIA Collective Communications Library), OpenMPI 같은 multi-node 학습용 구성 요소가 들어 있습니다. 이걸 빼면 다시 넣어야 합니다. 이번 slim image에는 없습니다.

> [!NOTE]
> **EBS snapshot 방식에서 시작은 5초인데 `import torch`는 왜 75초인가**
>
> Bottlerocket 노드에는 EBS volume이 두 개 있습니다.
>
> | volume | 들어 있는 것 | [I2-14b](test-scenarios.md#i2-14b)에서 |
> |---|---|---|
> | root volume(`/dev/xvda`) | Bottlerocket OS(운영체제)만. 읽기 전용 | AMI 그대로 |
> | data volume(`/dev/xvdb`) | **컨테이너 이미지 전부**(containerd 저장소)와 Pod 데이터 | 이미지를 받아 둔 EBS snapshot으로 만듦 |
>
> 컨테이너 시작에 필요한 정보와 PyTorch 파일은 **둘 다 같은 data volume**에 있습니다. 차이는 **얼마나 읽느냐**입니다.
> - **컨테이너 시작(5s)**: containerd는 "이미지가 이미 있다"는 목록 정보를 읽고, 이미 풀려 있는 이미지 디렉터리를 컨테이너에 연결(mount)하기만 합니다. 읽는 양이 적어서 snapshot에서 가져올 블록도 적습니다.
> - **`import torch`(75s)**: PyTorch·CUDA 라이브러리 파일 수 GB를 실제로 읽습니다. snapshot에서 만든 volume은 블록을 **처음 읽을 때** S3에서 가져오므로([EBS 문서](https://docs.aws.amazon.com/ebs/latest/userguide/initalize-volume.html)) 이때 느립니다.
> - 둘 다 노드가 정해진 뒤의 일이라 스케줄링과는 관계가 없습니다.
>
> **한 번 읽은 블록은 그 volume에 남으므로, 같은 노드의 다음 Pod부터는 빠를 것입니다**(EBS 문서 기준. 이 저장소에서는 같은 노드의 두 번째 실행을 재지 않았고, 비교값 2.1s는 이미지를 직접 받은 다른 노드([I2-11](test-scenarios.md#i2-11))에서 잰 값입니다). 하지만 **새 노드는 매번 처음부터**입니다. 노드마다 snapshot에서 새 volume을 만들기 때문입니다. 노드가 수시로 늘고 주는 GPU 클러스터에서는 대부분의 학습 Pod가 이 "처음"에 해당합니다. 그래서 Fast Snapshot Restore를 켭니다. 켜면 volume이 처음부터 다 준비된 상태로 만들어져서, 새 노드에서도 `import torch`가 6.2s였습니다([I2-14c](test-scenarios.md#i2-14c)).

#### FSR 없는 EBS snapshot vs SOCI parallel pull + 빠른 디스크

Fast Snapshot Restore(FSR)를 켜지 않아도 snapshot 방식은 SOCI parallel pull + gp3 1000 MiB/s와 크게 차이 나지 않았습니다. "학습 코드가 PyTorch를 불러올 때까지"로 맞춰 더하면 다음과 같습니다(모두 [I2](test-scenarios.md#i2), 새 노드 1대, 10.2GB 이미지).

| 방법 | Pod 생성 → 컨테이너 시작 | 첫 `import torch` | 합계(대략) |
|---|---|---|---|
| 기준(gp3 기본값, 일반 pull) | 257s | 약 2s | 약 259s |
| SOCI parallel pull + gp3 1000 MiB/s ([I2-6](test-scenarios.md#i2-6)) | 62s | 약 2s(이미지를 받은 노드의 값, [I2-11](test-scenarios.md#i2-11)) | 약 64s |
| EBS snapshot, FSR 없음 ([I2-14b](test-scenarios.md#i2-14b)) | 5s | 75.3s | 약 80s |
| EBS snapshot + FSR ([I2-14c](test-scenarios.md#i2-14c)) | 0s | 6.2s | 약 6s |

주의할 점:
- **`import torch`만 쟀습니다.** 실제 학습은 그 뒤에 CUDA, cuDNN, NCCL(NVIDIA Collective Communications Library) 라이브러리와 데이터 로더 코드를 더 읽습니다. snapshot 방식은 이 파일들도 처음 읽을 때 S3에서 가져오므로 차이가 더 벌어질 수 있습니다. SOCI 방식은 이미 디스크에 다 받아 두었으므로 이 비용이 없습니다.
- **디스크 조건이 다릅니다.** snapshot 노드의 data volume은 gp3 기본값(125 MiB/s)이었고, SOCI 노드는 1000 MiB/s였습니다.
- **노드 1대에서 잰 값입니다.** 노드가 많을 때 SOCI는 registry(ECR)에서 동시에 받고, snapshot은 노드마다 S3에서 블록을 가져옵니다. 규모가 커질 때의 차이는 재지 않았습니다.
- **운영 방식이 다릅니다.**

| | EBS snapshot(FSR 없음) | SOCI parallel pull + 빠른 디스크 |
|---|---|---|
| 이미지가 바뀌면 | snapshot을 다시 만들고 노드 설정(snapshot ID)을 바꿔야 함 | 할 일 없음. 어떤 이미지든 그대로 |
| 노드 OS | 이 저장소에서는 Bottlerocket으로만 시험 | EKS AL2023(nodeadm `FastImagePull`) |
| 비용 | snapshot 저장 비용. FSR이 없으니 시간당 비용·credit 제한 없음 | gp3 처리량 추가 비용(125 MiB/s 초과분) |
| registry 부하 | 없음 | 노드 수 × 이미지 크기 |

#### kubelet 병렬 pull

같은 노드에서 큰 이미지 두 개(training 10.2GB + inference 8.5GB)를 받았습니다. 노드는 매번 새 노드입니다.

| 경우 | `serializeImagePulls: true` | `false`(EKS AL2023 기본값) |
|---|---|---|
| Pod 1개, 컨테이너 2개 | 486s (256s + 229s) | 486s (259s + 227s) |
| Pod 2개, 컨테이너 1개씩 | 260s, 488s | 421s, 550s |

- **한 Pod 안의 컨테이너 이미지는 설정과 관계없이 차례로 받았습니다.** 두 경우 모두 kubelet 이벤트의 "including waiting" 시간이 pull 시간과 같았습니다.
- **Pod가 여럿이면 병렬로 받지만, 디스크가 병목이라 다 끝나는 시간은 줄지 않았습니다.** 오히려 첫 Pod가 늦어졌습니다(260s → 421s).

#### 모델 weight를 이미지 밖에 두기

S3에 둔 10 GiB(safetensors 1.25 GiB × 8개)를 m6i.xlarge(네트워크 최대 12.5 Gbps)의 Pod에서 읽었습니다. 8개 파일을 동시에 읽었습니다.

| 방법 | 시간 |
|---|---|
| `aws s3 cp --recursive` → 노드 디스크(emptyDir, gp3 기본값) | 68s |
| [Mountpoint for Amazon S3 CSI(Container Storage Interface) driver](https://github.com/awslabs/mountpoint-s3-csi-driver)로 마운트해서 읽기 | **9s** (약 1.1 GiB/s) |
| [FSx for Lustre](https://docs.aws.amazon.com/fsx/latest/LustreGuide/what-is.html) SCRATCH_2 1.2 TiB(S3 연결): 첫 읽기 / 두 번째 읽기 | 63s / 18s |

- Mountpoint는 노드 디스크를 거치지 않아 네트워크 속도에 가깝게 읽었습니다(두 번 재서 9s, 10s).
- FSx for Lustre는 첫 읽기 때 S3에서 파일을 가져오느라 느렸고(63s), 그 뒤에는 18s(약 570 MiB/s)였습니다. SCRATCH_2 1.2 TiB의 네트워크 처리량은 기본 약 240 MB/s이고 순간 최대가 더 높습니다([FSx 성능](https://docs.aws.amazon.com/fsx/latest/LustreGuide/performance.html)). 노드 수가 많아 같은 파일을 여러 노드가 읽거나, checkpoint를 써야 하면 FSx가 맞습니다. 노드 1대에서 한 번 읽는 이번 측정에서는 Mountpoint가 빨랐습니다.
- FSx for Lustre에서 S3 경로는 그대로 보입니다(`ImportPath=s3://<bucket>/models` → `/models/demo/...`). Mountpoint는 `prefix models/`를 마운트 루트로 씁니다(`/demo/...`).
- FSx for Lustre는 버전을 주지 않고 만들면 Lustre **2.10**으로 만들어졌습니다. 이 file system은 AL2023(kernel 6.12) 노드에서 마운트되지 않았습니다(`rc = -22`). 보안 그룹 규칙(FSx 보안 그룹 자기 자신 허용, 클러스터 보안 그룹에 FSx 보안 그룹 허용, TCP 988과 1018~1023)을 더해도 같았고, `--file-system-type-version 2.15`로 다시 만들자 바로 마운트됐습니다.

#### Mountpoint for Amazon S3란

> [!NOTE]
> **[Mountpoint for Amazon S3](https://github.com/awslabs/mountpoint-s3)**: AWS가 만든 오픈소스 file client입니다. S3 bucket을 Linux 디렉터리처럼 마운트해서 `open`, `read` 같은 파일 연산으로 object를 읽게 해 줍니다. 큰 파일을 순서대로 읽을 때 S3에 요청을 여러 개 동시에 보내 처리량을 높이도록 만들어졌습니다. **[Mountpoint for Amazon S3 CSI driver](https://docs.aws.amazon.com/eks/latest/userguide/s3-csi.html)**는 이것을 Kubernetes volume(PersistentVolume)으로 쓰게 해 주는 CSI driver이고, EKS add-on(`aws-mountpoint-s3-csi-driver`)으로 설치합니다.

**"9s"가 무엇을 잰 값인가.** Pod 안에서 마운트한 디렉터리의 safetensors 파일 8개(1.25 GiB × 8 = 10 GiB)를 동시에 `cat > /dev/null`로 끝까지 읽는 데 걸린 시간입니다([i2-weights.sh](../scripts/i2-weights.sh)). 약 1.1 GiB/s(약 9.5 Gbps)로, m6i.xlarge의 네트워크 최대치(12.5 Gbps)에 가깝습니다. 읽은 데이터는 노드 디스크에 쓰지 않으므로 gp3 125 MiB/s 제한을 받지 않습니다. `aws s3 cp`(68s)가 느린 것은 받는 속도가 아니라 노드 디스크에 10 GiB를 써야 하기 때문입니다. 다만 이 값은 **파일을 읽기만 한 시간**입니다. PyTorch가 weight를 GPU 메모리에 올리는 시간은 재지 않았습니다. 캐시를 켜지 않았기 때문에 두 번째 읽기(10s)도 S3에서 다시 받았습니다.

**설정 순서** (이 저장소에서 쓴 방법, 명령은 아래 [명령어](#명령어)의 "모델 weight(17)")

1. **IAM 권한**: CSI driver의 ServiceAccount `kube-system/s3-csi-driver-sa`에 bucket 읽기 권한(`s3:ListBucket`, `s3:GetObject`)을 줍니다. 여기서는 EKS Pod Identity association으로 줬습니다. 쓰기도 하려면 `s3:PutObject`, `s3:AbortMultipartUpload`, 지우려면 `s3:DeleteObject`가 더 필요합니다.
2. **add-on 설치**: `eksctl create addon --name aws-mountpoint-s3-csi-driver`
3. **PersistentVolume과 PersistentVolumeClaim**: static provisioning만 됩니다(bucket을 PV가 만들지 않고, 있는 bucket을 PV에 연결). [manifests/i2/weights.yaml](../manifests/i2/weights.yaml)의 `i2-weights-s3`입니다.

   ```yaml
   apiVersion: v1
   kind: PersistentVolume
   metadata: {name: i2-weights-s3}
   spec:
     capacity: {storage: 1200Gi}          # 필수 필드라 넣지만 Mountpoint는 쓰지 않음
     accessModes: [ReadOnlyMany]
     storageClassName: ""                 # static provisioning
     claimRef: {namespace: i2-weights, name: weights-s3}
     mountOptions: [region ap-northeast-2, prefix models/, read-only]   # bucket의 models/ 아래만 마운트
     csi:
       driver: s3.csi.aws.com
       volumeHandle: i2-weights-s3        # 클러스터 안에서 유일한 아무 이름
       volumeAttributes: {bucketName: <bucket>}
   ```

4. **Pod에서 마운트**: 보통 volume처럼 `persistentVolumeClaim.claimName: weights-s3`를 쓰고 `volumeMounts`로 `/w`에 붙입니다. 그러면 `s3://<bucket>/models/demo/x.safetensors`가 Pod 안에서 `/w/demo/x.safetensors`로 보입니다.

**주의할 점** ([Mountpoint file system behavior](https://github.com/awslabs/mountpoint-s3/blob/main/doc/SEMANTICS.md), [CSI driver caching](https://github.com/awslabs/mountpoint-s3-csi-driver/blob/main/docs/CACHING.md))

- **POSIX(Portable Operating System Interface) file system 기능을 모두 지원하지는 않습니다.** 새 파일을 순서대로 쓰는 것은 되지만 기존 파일을 고치거나 덧붙이는 것은 기본으로 안 됩니다(`--allow-overwrite`를 주면 통째로 다시 쓰기만 가능). 일반 bucket에서는 파일 rename, 디렉터리 삭제·rename, symbolic link와 hard link가 안 됩니다. 삭제는 `--allow-delete`가 있어야 합니다. 그래서 **weight와 데이터를 읽는 용도**에 맞고, 여러 노드가 같이 쓰는 checkpoint 디렉터리 같은 용도에는 FSx for Lustre가 맞습니다.
- **캐시는 기본으로 꺼져 있습니다.** 같은 파일을 여러 번 읽으면 PV `volumeAttributes`에 `cache: emptyDir`(`cacheEmptyDirSizeLimit`로 크기 제한 권장, `cacheEmptyDirMedium: Memory`면 메모리) 또는 `cache: ephemeral`(EBS 같은 별도 volume)을 줍니다. metadata 캐시는 `mountOptions`의 `metadata-ttl`로 정합니다. 이 저장소에서는 캐시를 켜지 않았습니다.
- 다른 사용자(uid)로 도는 컨테이너가 읽으려면 `mountOptions`에 `allow-other`나 `uid`/`gid`가 필요할 수 있습니다. 이번 측정은 busybox(root)라 넣지 않았습니다.
- 학습 노드 여러 대가 같은 weight를 동시에 읽으면 노드마다 S3에서 따로 받습니다. 처리량은 S3가 받아 주지만, 요청 수가 많으면 S3 prefix당 요청 한도(GET 초당 5,500회)를 생각해야 합니다([S3 성능 가이드](https://docs.aws.amazon.com/AmazonS3/latest/userguide/optimizing-performance.html)).

#### Fast Snapshot Restore 비용과 켜고 끄는 시점

**가격(서울):** [Fast Snapshot Restore(FSR)](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-fast-snapshot-restore.html)는 **DSU-hour(Data Services Unit-Hour)당 $0.855**입니다(AWS Price List API, `APN2-EBS:FastSnapshotRestore`).
- snapshot 1개를 AZ 1개에서 켜 둔 1시간이 1 DSU-hour입니다.
- 켜 둔 시간을 분 단위로 계산하고, **최소 1시간**은 냅니다([EBS 가격](https://aws.amazon.com/ebs/pricing/)).
- volume 크기나 개수와는 관계없습니다.

| 경우 | 계산 | 비용 |
|---|---|---|
| 이번 테스트: snapshot 1개, AZ 2a, 약 16분 켬 | 최소 1시간 | 약 $0.86 |
| snapshot 1개, AZ 1개, 한 달 내내 | $0.855 × 730시간 | 약 $624/월 |
| snapshot 1개, AZ 3개, 한 달 내내 | × 3 | 약 $1,872/월 |
| 학습 이미지 3종 × AZ 3개, 한 달 내내 | × 9 | 약 $5,617/월 |

FSR과 별도로 snapshot 저장 요금(GB-월)이 듭니다. 이미지가 바뀌어 snapshot을 새로 뜨면 FSR도 새 snapshot에 다시 켜야 합니다.

**FSR은 volume을 만드는 순간에만 쓰입니다.** FSR이 켜진 snapshot에서 만든 volume은 만들어질 때 이미 완전히 초기화되어 있습니다(`FastRestored: True`). 그 뒤에 FSR을 꺼도 이미 만든 volume은 계속 빠릅니다. 그래서 **노드를 띄우기 전에 켜고, 노드의 data volume이 다 만들어지면 바로 꺼도 됩니다.** 학습이 끝날 때까지 켜 둘 필요가 없습니다. 이렇게 쓰면 대개 최소 과금(1시간)만 냅니다.

순서
1. FSR을 켭니다.
2. 상태가 `enabled`가 될 때까지 기다립니다.
   - 이번에는 enabling → optimizing → enabled에 약 4.5분 걸렸습니다(80GiB snapshot).
   - AWS 문서는 optimizing에 snapshot 1TiB당 약 60분이 걸린다고 합니다.
3. `enabled` 뒤에도 몇 분 더 기다립니다.
   - 이번에는 `enabled` 23초 뒤에 만든 volume에 FSR이 적용되지 않았습니다(`FastRestored` 값 없음).
4. node group을 늘립니다.
5. 새 volume이 모두 `FastRestored: True`인지 확인합니다.
6. FSR을 끕니다.

주의
- **FSR을 끈 뒤에 새로 뜨는 노드는 FSR이 없습니다.** 노드 장애로 교체되거나 cluster autoscaler·Karpenter가 노드를 더 띄우면, 그 노드는 처음 읽을 때 다시 느립니다(14b: `import torch` 75s).
- **한 번에 빠르게 만들 수 있는 volume 수에 제한이 있습니다([volume creation credit](https://docs.aws.amazon.com/ebs/latest/userguide/volume-creation-credits.html)).** snapshot × AZ마다 credit 통이 하나 있고, volume 하나를 만들 때마다 credit 1개를 씁니다. 통 크기는 `MAX(1, MIN(10, 1024 ÷ snapshot 크기 GiB))`, 채워지는 속도는 시간당 `MIN(10, 1024 ÷ snapshot 크기 GiB)`개입니다. 이번 80GiB snapshot이면 **최대 10개, 한 시간에 10개(6분에 1개)** 입니다. 노드 수십 대를 한 번에 띄우면 10대를 넘는 노드는 FSR 없이 만들어지므로, 5번에서 확인해야 합니다.
- **켠 직후에는 credit이 0개입니다.** 통은 0에서 시작해 위 속도로 찹니다. 80GiB라면 켜고 약 6분 뒤에 첫 credit이 생기고, 10개가 다 차려면 약 1시간이 걸립니다. I2-14c에서 `enabled`가 된 23초 뒤에 만든 volume이 fast restore되지 않았고 몇 분 뒤 만든 volume은 됐는데, 이 credit 규칙과 맞습니다(credit 수를 직접 보지는 않았으므로 추정입니다).
- 큰 학습 Job 앞에서 노드를 한꺼번에 띄우는 경우에 잘 맞습니다. 노드가 수시로 들고 나는 클러스터라면 FSR을 계속 켜 두어야 해서 비용이 커집니다. 그 경우 SOCI parallel pull + gp3 1000 MiB/s(62s, 추가 비용은 gp3 throughput과 IOPS 요금)를 먼저 검토합니다.

로그: [results/i2-pull-methods/](../results/i2-pull-methods/) · 노드 설정 [infra/nodegroup-i2.yaml](../infra/nodegroup-i2.yaml)

### 명령어

공통: 노드 group 만들기와 측정

```bash
# 방법별 node group(1대, AZ 2a)만 골라서 만든다
eksctl create nodegroup -f infra/nodegroup-i2.yaml --include='i2-base,i2-gp3hi'

# 노드에 설정이 들어갔는지 확인(containerd snapshotter, kubelet, soci, 디스크)
./scripts/i2-node-check.sh i2-gp3hi

# 측정: role의 노드에 이미지를 받는 Pod를 nodeName으로 놓고 시간을 잰다
REG=<account>.dkr.ecr.ap-northeast-2.amazonaws.com
ROLE=i2-gp3hi IMAGE=$REG/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2 \
  LABEL="gp3 1000 MiB/s" ./scripts/i1-image-pull.sh measure
# 컨테이너가 뜬 뒤 명령도 재려면 EXEC='python -c "import torch"', 이미지 2개는 IMAGE2=..., Pod 2개로 나누려면 SPLIT=1

# 한 Pod의 pull 시간만 보려면
kubectl describe pod <pod> | grep -E 'Pulling|Pulled'
```

VPC endpoint와 private ECR로 복사 ([I1](test-scenarios.md#i1)과 같음)

```bash
./infra/vpc-endpoints-ecr.sh create          # ecr.api, ecr.dkr interface endpoint + S3 gateway endpoint
aws ecr create-repository --repository-name i2/pytorch-training
aws ecr get-login-password | docker login $REG -u AWS --password-stdin
docker pull public.ecr.aws/deep-learning-containers/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2
docker tag  public.ecr.aws/deep-learning-containers/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2 $REG/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2
docker push $REG/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2
```

디스크(3, 4): eksctl managed node group 설정

```yaml
# gp3 throughput, IOPS
volumeType: gp3
volumeIOPS: 16000
volumeThroughput: 1000
# instance store NVMe RAID0: containerd, kubelet, SOCI 저장소를 /mnt/k8s-disks/0(md RAID0)에 bind mount
overrideBootstrapCommand: |
  apiVersion: node.eks.aws/v1alpha1
  kind: NodeConfig
  spec:
    instance:
      localStorage:
        strategy: RAID0
```

SOCI parallel pull(5~7): [nodeadm](https://awslabs.github.io/amazon-eks-ami/nodeadm/) feature gate. vCPU 4개, 메모리 7GiB 이상인 노드에서만 켜집니다.

```yaml
overrideBootstrapCommand: |
  apiVersion: node.eks.aws/v1alpha1
  kind: NodeConfig
  spec:
    featureGates:
      FastImagePull: true
```

```bash
# 노드에서 확인: containerd snapshotter가 soci, kubelet이 soci socket을 image service로 쓰는지
grep -n 'snapshotter = "soci"' /etc/containerd/config.toml
grep -A6 '^\[pull_modes.parallel_pull_unpack\]' /etc/soci-snapshotter-grpc/config.toml   # enable = true, 다운로드 20, 압축 해제 12
```

kubelet 병렬 pull(8, 9)

```yaml
overrideBootstrapCommand: |
  apiVersion: node.eks.aws/v1alpha1
  kind: NodeConfig
  spec:
    kubelet:
      config:
        serializeImagePulls: true     # EKS AL2023 기본값은 false(병렬), maxParallelImagePulls는 설정 안 됨(제한 없음)
```

ECR pull through cache(10)

```bash
aws ecr create-pull-through-cache-rule --ecr-repository-prefix ecr-public --upstream-registry-url public.ecr.aws
# 이미지 주소: <account>.dkr.ecr.<region>.amazonaws.com/ecr-public/<public ECR 경로>:<tag>
#   예) $REG/ecr-public/deep-learning-containers/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2
# 첫 pull 때 repository가 자동으로 만들어진다
aws ecr describe-repositories --query 'repositories[?starts_with(repositoryName,`ecr-public`)].repositoryName'
```

노드 역할에 권한을 더해야 합니다. eksctl 기본 노드 역할의 `AmazonEC2ContainerRegistryPullOnly`에는 `ecr:BatchImportUpstreamImage`는 있지만 `ecr:CreateRepository`는 없습니다.

```yaml
iam:
  attachPolicy:
    Version: "2012-10-17"
    Statement:
      - Effect: Allow
        Action: ["ecr:CreateRepository", "ecr:BatchImportUpstreamImage"]
        Resource: "arn:aws:ecr:ap-northeast-2:<account>:repository/ecr-public/*"
```

DaemonSet pre-pull(11): [manifests/i2/prepull-daemonset.yaml](../manifests/i2/prepull-daemonset.yaml)

```bash
kubectl apply -f manifests/i2/prepull-daemonset.yaml   # init container가 큰 이미지를 받고 끝, pause만 남는다
kubectl -n kube-system get pods -l app=prepull-pytorch -o wide
```

Spegel(12): [manifests/i2/spegel-values.yaml](../manifests/i2/spegel-values.yaml). AL2023는 containerd 설정을 바꿔야 합니다(unpack한 layer를 지우지 않기, mirror 설정 경로를 하나로).

```yaml
overrideBootstrapCommand: |
  apiVersion: node.eks.aws/v1alpha1
  kind: NodeConfig
  spec:
    containerd:
      config: |
        [plugins.'io.containerd.cri.v1.images']
        discard_unpacked_layers = false
        [plugins.'io.containerd.cri.v1.images'.registry]
        config_path = "/etc/containerd/certs.d"
```

```bash
helm upgrade --install spegel oci://ghcr.io/spegel-org/helm-charts/spegel -n spegel --create-namespace \
  --version 0.8.3 -f manifests/i2/spegel-values.yaml
cat /etc/containerd/certs.d/_default/hosts.toml        # 노드: 모든 registry를 Spegel로 보낸다
# peer에서 받았는지: Spegel Pod의 metric
kubectl run m --rm -i --restart=Never --image=busybox -- wget -qO- http://<spegel Pod IP>:9090/metrics | grep spegel_mirror_requests_total
```

Dragonfly(13): [manifests/i2/dragonfly-values.yaml](../manifests/i2/dragonfly-values.yaml). 노드 containerd 설정은 Spegel과 같습니다.

```bash
helm repo add dragonfly https://dragonflyoss.github.io/helm-charts/
helm install dragonfly dragonfly/dragonfly -n dragonfly-system --create-namespace --version 1.11.4 \
  -f manifests/i2/dragonfly-values.yaml --wait
# chart 기본값의 seed client 요청(8 CPU, 16Gi)은 작은 노드에 안 들어가서 values에서 줄였다
# peer에서 받았는지: dfdaemon metric(BACK_TO_SOURCE = registry, REMOTE_PEER = 다른 노드)
kubectl -n dragonfly-system exec <client Pod> -c client -- curl -s http://127.0.0.1:4002/metrics | grep download_traffic
```

Bottlerocket EBS snapshot data volume(14, 14b, 14c)

```bash
# 1) Bottlerocket 노드(eksctl amiFamily: Bottlerocket)에서 이미지를 한 번 받은 뒤 data volume(/dev/xvdb)을 snapshot
#    여기서는 privileged Pod에서 sync만 하고 떴다. aws-samples/bottlerocket-images-cache의 snapshot.sh는 인스턴스를 멈추고 뜬다
aws ec2 create-snapshot --volume-id <xvdb volume> --description "bottlerocket data volume with pytorch-training"
# 2) launch template: /dev/xvdb를 snapshot에서 만든다(AMI는 지정하지 않음)
aws ec2 create-launch-template --launch-template-name i2-br-snap --launch-template-data '{
  "BlockDeviceMappings":[{"DeviceName":"/dev/xvdb","Ebs":{"SnapshotId":"snap-...","VolumeSize":80,"VolumeType":"gp3"}}],
  "MetadataOptions":{"HttpTokens":"required","HttpPutResponseHopLimit":2}}'
# 3) managed node group
aws eks create-nodegroup --cluster-name k8s-gpu-sched --nodegroup-name i2-br-snap --ami-type BOTTLEROCKET_x86_64 \
  --instance-types m6i.xlarge --subnets <subnet> --node-role <node role ARN> \
  --launch-template name=i2-br-snap,version=1 --scaling-config minSize=0,maxSize=2,desiredSize=1
# 4) 첫 읽기를 빠르게: Fast Snapshot Restore(snapshot × AZ마다 시간당 과금, 최소 1시간)
#    노드를 띄우기 전에 켜고, data volume이 다 만들어지면 끈다
SNAP=snap-...; AZ=ap-northeast-2a
aws ec2 enable-fast-snapshot-restores --availability-zones $AZ --source-snapshot-ids $SNAP
until [ "$(aws ec2 describe-fast-snapshot-restores --filters Name=snapshot-id,Values=$SNAP \
        --query 'FastSnapshotRestores[0].State' --output text)" = enabled ]; do sleep 15; done
sleep 180   # enabled 직후에 만든 volume에는 적용되지 않은 적이 있다
aws eks update-nodegroup-config --cluster-name k8s-gpu-sched --nodegroup-name i2-br-snap \
  --scaling-config minSize=0,maxSize=2,desiredSize=1
# 새 노드의 xvdb가 FastRestored=True인지 확인(빈 값이면 FSR이 적용되지 않은 것)
aws ec2 describe-volumes --filters Name=snapshot-id,Values=$SNAP \
  --query 'Volumes[].[VolumeId,FastRestored,CreateTime]' --output text
aws ec2 describe-volume-status --volume-ids <volume> --query 'VolumeStatuses[0].InitializationStatusDetails'
# 다 만들어졌으면 끈다(이미 만든 volume은 계속 빠르다). disabled가 된 뒤에도 목록에는 남는다
aws ec2 disable-fast-snapshot-restores --availability-zones $AZ --source-snapshot-ids $SNAP
```

SOCI lazy loading(15): SOCI index는 EKS AL2023 노드에 들어 있는 `soci` CLI로 만들었습니다([scripts/i2-soci-convert.sh](../scripts/i2-soci-convert.sh)). 10.2GB 이미지에 208초 걸렸습니다.

```bash
# 노드에서(root): 원본을 받고 SOCI index manifest v2가 붙은 새 이미지를 만들어 push
ctr -n soci-build images pull --user AWS:$TOKEN $REG/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2
soci --namespace soci-build convert $REG/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2 $REG/i2/pytorch-training:2.5.1-soci
ctr -n soci-build images push --user AWS:$TOKEN $REG/i2/pytorch-training:2.5.1-soci
```

노드는 FastImagePull로 soci snapshotter를 붙이고 parallel pull만 끕니다. 그러면 soci 기본값인 lazy loading(`soci_v2`)이 주 모드가 됩니다.

```yaml
preBootstrapCommands:   # nodeadm이 설정을 쓴 뒤, containerd를 띄우기 전에 실행된다
  - "sed -i '/^\\[pull_modes.parallel_pull_unpack\\]/,/^\\[/ s/^enable = true/enable = false/' /etc/soci-snapshotter-grpc/config.toml"
overrideBootstrapCommand: |
  apiVersion: node.eks.aws/v1alpha1
  kind: NodeConfig
  spec:
    featureGates:
      FastImagePull: true
```

```bash
# 노드에서 확인: layer마다 FUSE(Filesystem in Userspace) mount가 생긴다
mount | grep fuse.rawBridge
journalctl -u soci-snapshotter | grep 'fetching SOCI index'
```

slim image(16): [images/pytorch-slim/Dockerfile](../images/pytorch-slim/Dockerfile)

```bash
docker build -t $REG/i2/pytorch-slim:2.5.1-cu124 images/pytorch-slim && docker push $REG/i2/pytorch-slim:2.5.1-cu124
```

모델 weight(17): [manifests/i2/weights.yaml](../manifests/i2/weights.yaml), [scripts/i2-weights.sh](../scripts/i2-weights.sh)

```bash
# IAM(Identity and Access Management): EKS Pod Identity(CSI driver와 테스트 Pod가 같은 읽기 정책을 쓴다)
eksctl create podidentityassociation --cluster k8s-gpu-sched --namespace kube-system \
  --service-account-name s3-csi-driver-sa --role-name i2-s3-csi-driver --permission-policy-arns <s3 read policy>
eksctl create addon --cluster k8s-gpu-sched --name aws-mountpoint-s3-csi-driver
eksctl create addon --cluster k8s-gpu-sched --name aws-fsx-csi-driver
# FSx for Lustre: S3 bucket과 연결, 버전 2.15를 꼭 준다
aws fsx create-file-system --file-system-type LUSTRE --file-system-type-version 2.15 --storage-capacity 1200 \
  --subnet-ids <subnet> --security-group-ids <sg: VPC CIDR와 자기 자신에서 tcp 988, 1018-1023> \
  --lustre-configuration "DeploymentType=SCRATCH_2,ImportPath=s3://<bucket>/models"
kubectl apply -f manifests/i2/weights.yaml          # static provisioning PV/PVC 2개
./scripts/i2-weights.sh s3cp; ./scripts/i2-weights.sh mp; ./scripts/i2-weights.sh fsx
```

## 단계별 시간 (I3)

이미지 pull은 **다운로드 → 압축 해제(gunzip) → 디스크 쓰기(snapshot)** 세 단계입니다. [I2](test-scenarios.md#i2)에서 "노드 하나에서는 디스크가 병목"이라고 했는데, 단계를 하나씩 따로 재서 어느 단계가 얼마나 걸리는지 확인했습니다([I3](test-scenarios.md#i3)).

- 인스턴스: m6i.xlarge 4대, AL2023, containerd 2.3.7(`ctr`), 경로는 internet gateway([I2](test-scenarios.md#i2)의 VPC endpoint와 다름)
- 디스크: gp3 기본값(3000 IOPS(Input/Output Operations Per Second), 125 MiB/s)과 gp3 16000 IOPS / 1000 MiB/s
- 이미지: [I2](test-scenarios.md#i2)와 같은 `pytorch-training`(layer 43개, 압축 10.21GB, 압축을 풀면 20.01GB)
- 스크립트: [scripts/i3-pull-stages.sh](../scripts/i3-pull-stages.sh), 로그: [stages.md](../results/i3-pull-stages/stages.md)

| 단계 | gp3 125 MiB/s | gp3 1000 MiB/s | 무엇을 쟀나 |
|---|---|---|---|
| 1. 네트워크만 | 62.7s | 62.0s | layer blob을 registry에서 받아 버림(`curl` 동시 3개, containerd 기본 `max_concurrent_downloads`와 같음). 약 165 MB/s |
| 2. 다운로드 + 저장 | **77.6s** | 66.6s | `ctr content fetch`: 압축된 blob 10.21GB를 content store에 씀 |
| 3. unpack | **210.5s** | **171.9s** | content가 이미 있는 상태에서 `ctr images pull`: 압축 해제 + snapshot(overlayfs)에 20GB 쓰기 |
| 4. 압축 해제만 | 132.1s | 132.5s | `gzip -dc`로 layer를 차례로 풀어 버림(CPU 코어 1개) |
| 5. 디스크 쓰기만 | **151.6s** | 62.7s | 압축을 푼 크기(19,085 MiB)만큼 `dd oflag=direct` |
| 2 + 3 | 288.1s | 238.5s | |
| 한 번에 pull | 280.9s | 231.4s | `ctr images pull` 한 번(다른 인스턴스, 같은 조건) |

**해석**

- **gp3 기본값에서는 디스크가 모든 단계를 막습니다.** 압축된 blob 10.21GB를 쓰는 데 77.6초(125 MiB/s로 쓰면 약 78초), 압축을 푼 20GB를 쓰는 데 151.6초입니다. pull 한 번에 디스크에 약 30GB를 쓰므로 125 MiB/s에서는 네트워크(62초)가 아무리 빨라도 약 230초 밑으로 내려가지 않습니다. [I2](test-scenarios.md#i2)의 기준 257초와 SOCI parallel pull + gp3 기본값 277초가 이 값 근처인 이유입니다.
- **디스크를 1000 MiB/s로 올리면 압축 해제가 다음 병목입니다.** 20GB 쓰기는 62.7초로 줄지만, gzip은 layer마다 CPU 코어 1개로 풀어서 132초가 걸립니다. unpack(171.9초)이 압축 해제만(132초)보다 조금 긴 정도라, 이 조건에서는 CPU가 시간을 정합니다. [I2](test-scenarios.md#i2)의 gp3 1000 MiB/s 148초도 이 132초 근처입니다.
- **SOCI parallel pull + gp3 1000 MiB/s([I2](test-scenarios.md#i2) 62초)는 네트워크 시간(62초)과 같습니다.** [SOCI parallel pull](https://github.com/awslabs/soci-snapshotter/blob/main/docs/parallel-mode.md)은 layer 여러 개를 동시에 풀 수 있고(`max_concurrent_unpacks_per_image`), 풀고 난 압축 blob을 지울 수 있습니다(`discard_unpacked_layers`). 그래서 코어 1개의 132초 한계가 없어지고, 디스크도 CPU도 막지 않으면 다운로드 시간만 남는 것으로 보입니다. [I2](test-scenarios.md#i2)와 I3의 값을 맞춰 본 해석입니다. EKS AMI의 `FastImagePull`이 이 값을 무엇으로 두는지, SOCI의 단계별 시간은 따로 확인하지 않았습니다.
- **`ctr images pull`은 다운로드와 unpack을 거의 겹치지 않았습니다.** 한 번에 pull한 시간이 2 + 3과 거의 같습니다(280.9 ≈ 288.1, 231.4 ≈ 238.5).

> [!NOTE]
> [I3](test-scenarios.md#i3)의 `ctr` 값은 [I2](test-scenarios.md#i2)의 kubelet(CRI(Container Runtime Interface)) 값과 바로 비교하지 않습니다. 쓴 도구(`ctr` vs CRI), AMI(일반 AL2023 + dnf containerd vs EKS AL2023 AMI), 경로(internet gateway vs VPC endpoint)가 다릅니다. 실제로 gp3 1000 MiB/s에서 kubelet은 148초, `ctr`은 231초였습니다. I3에서는 **어느 단계가 병목인지**만 봅니다.

**그래서 노드 하나를 빠르게 하려면** 디스크 처리량(gp3 `volumeThroughput`)과 압축 해제 병렬화(SOCI parallel pull)를 **함께** 올려야 합니다. 하나만 올리면 다른 하나가 막습니다. 이미지를 작게 만드는 방법([I2-16](test-scenarios.md#i2-16), 67초)은 세 단계의 양을 모두 줄입니다.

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

| 방향 | 방법 | 효과 | 주의 | [I2](test-scenarios.md#i2) (노드 1대, 기준 257s) |
|---|---|---|---|---|
| **기준** | 아무것도 적용하지 않음(m6i.xlarge, gp3 기본값, EKS AL2023 기본 containerd, private ECR + VPC endpoint) | | | **257s** (2) |
| **이미지를 작게** | multi-stage build, 불필요한 패키지 제거, 자주 바뀌는 코드는 마지막 layer에 | 받는 양 자체가 줄어듭니다. base layer를 팀끼리 같이 쓰면 노드에 이미 있는 layer는 다시 받지 않습니다 | 빌드 규칙을 맞춰야 합니다 | slim image 3.07GB: **67s** (16) |
| | **모델 가중치와 데이터는 이미지 밖에** 둡니다: [Mountpoint for Amazon S3 CSI driver](https://github.com/awslabs/mountpoint-s3-csi-driver), [Amazon FSx for Lustre](https://docs.aws.amazon.com/fsx/latest/LustreGuide/what-is.html) | 이미지가 수 GB 줄어듭니다. 데이터는 학습 중에 병렬로 읽습니다 | 스토리지 구성이 필요합니다 | 10 GiB: Mountpoint **9s**, FSx 첫 읽기 63s / 다음 18s, `aws s3 cp` 68s (17) |
| **가까운 곳에서 받기** | 같은 리전의 Amazon ECR(Elastic Container Registry) + [VPC(Virtual Private Cloud) endpoint](https://docs.aws.amazon.com/AmazonECR/latest/userguide/vpc-endpoints.html)(`ecr.api`, `ecr.dkr`, S3 gateway endpoint) | NAT gateway를 지나지 않습니다. ECR layer는 S3에서 내려오므로 S3 gateway endpoint가 필요합니다 | 가장 먼저 할 일입니다. **[I1](test-scenarios.md#i1)에서 128대까지 시간이 늘지 않음을 확인**(NAT gateway 경로는 128대에서 2.8배 느림) | 모든 [I2](test-scenarios.md#i2) 측정이 이 경로 |
| | [ECR pull through cache](https://docs.aws.amazon.com/AmazonECR/latest/userguide/pull-through-cache.html) | Docker Hub, NGC 같은 외부 이미지를 처음 한 번만 받고 이후에는 ECR에서 받습니다 | ECR 기능입니다. upstream은 ECR Public, Kubernetes registry, Quay(인증 불필요), Docker Hub, GitHub·GitLab·Azure Container Registry, Chainguard(Secrets Manager 인증 필요), 다른 계정 ECR입니다. 노드 역할에 `ecr:CreateRepository`가 필요합니다(eksctl 기본 역할에 없음). VPC endpoint만 있는 환경이어도 첫 pull에는 인터넷 경로가 필요할 수 있습니다(문서) | miss 255s / hit 264s: 빨라지지 않음 (10) |
| **노드끼리 나눠 받기 (P2P, Peer-to-Peer)** | [Dragonfly](https://d7y.io/) | 한 노드가 받은 layer 조각을 다른 노드가 바로 가져갑니다. 노드 수가 많을수록 registry로 나가는 트래픽이 줄어듭니다 | 별도 구성 요소(scheduler, seed peer)를 운영해야 합니다 | 363s / 428s: peer에서 받았지만 디스크에 한 번 더 써서 느려짐 (13) |
| | [Spegel](https://github.com/spegel-org/spegel) | 노드의 containerd 캐시를 클러스터 안 mirror로 공유합니다. 상태를 저장하지 않아 구성이 단순합니다 | README에 "API가 바뀔 수 있고 지원은 best-effort, 홈랩과 개인 사용자 중심"이라고 적혀 있습니다. AL2023에서는 containerd 설정을 바꿔야 합니다 | 260s / 254s: peer에서 받았지만 디스크가 병목이라 그대로 (12) |
| **미리 받아 두기** | DaemonSet으로 pre-pull, 또는 [kube-fledged](https://github.com/senthilrch/kube-fledged) | 학습 Job이 오기 전에 노드 캐시를 채웁니다. Job은 바로 시작됩니다(**[I1c](test-scenarios.md#i1c): 1초**) | 이미지 버전이 바뀔 때마다 다시 받아야 합니다 | 노드가 들어온 뒤 DaemonSet이 이미지를 받는 데 270s. 그 뒤에 온 학습 Pod는 **0~1s**에 시작 (11) |
| | 이미지가 들어 있는 **EBS 스냅샷을 노드 data volume으로** 사용 ([Bottlerocket data volume](https://aws.amazon.com/blogs/containers/reduce-container-startup-time-on-amazon-eks-with-bottlerocket-data-volume/)) | 노드가 뜨는 순간 이미지가 있습니다. [EKS best practices](https://docs.aws.amazon.com/eks/latest/best-practices/aiml-performance.html)에서 권장합니다 | 스냅샷 갱신 파이프라인이 필요합니다. snapshot에서 만든 volume은 처음 읽을 때 느립니다 | 학습 Pod 시작 **5s**(이미지가 이미 디스크에 있음). 하지만 snapshot으로 만든 EBS volume은 데이터를 처음 읽을 때 S3에서 가져와서 느립니다. PyTorch 파일을 처음 읽는 `import torch`가 75s(이미지를 직접 받은 노드는 2.1s).<br>FSR(Fast Snapshot Restore)을 켜면 시작 **0s**, `import torch` **6.2s** (14b, 14c) |
| **빨리 받기** | [SOCI(Seekable OCI) parallel pull mode](https://aws.amazon.com/blogs/containers/introducing-seekable-oci-parallel-pull-mode-for-amazon-eks/) | layer 하나를 HTTP range 요청 여러 개로 나눠 받고, 압축 해제도 병렬로 합니다. 블로그 예에서 10.7GB 이미지가 1분 53초 → 45초. 최신 EKS AL2023, Bottlerocket AMI(Amazon Machine Image)에 들어 있습니다 | 디스크가 병목이 되지 않게 EBS 1000 MiB/s, 16K IOPS 이상이나 instance store NVMe를 권장합니다 | gp3 기본값 277s(효과 없음), **gp3 1000 MiB/s와 함께 62s** (5, 6) |
| | kubelet [`serializeImagePulls: false`](https://kubernetes.io/docs/concepts/containers/images/), `maxParallelImagePulls` | 한 노드에서 여러 이미지(sidecar 포함)를 동시에 받습니다 | 이미지 하나를 빨리 받게 해 주지는 않습니다 | 한 Pod 안의 컨테이너는 설정과 관계없이 차례로 받음. Pod 2개는 병렬이어도 끝나는 시간이 같음 (8, 9) |
| | containerd 저장소를 **instance store NVMe**로 ([nodeadm](https://awslabs.github.io/amazon-eks-ami/nodeadm/) local storage RAID0) | p4d, p5 같은 GPU 인스턴스의 NVMe를 쓰면 압축 해제와 쓰기가 빨라집니다 | 노드가 내려가면 캐시가 사라집니다 | m6id.xlarge 195s. gp3 1000 MiB/s(148s)보다 느림 (4) |
| **늦게 받기 (lazy loading)** | [SOCI 기본 모드](https://github.com/awslabs/soci-snapshotter), [stargz-snapshotter (eStargz)](https://github.com/containerd/stargz-snapshotter), [Nydus](https://nydus.dev/) | 필요한 파일만 먼저 받아 컨테이너를 바로 시작합니다 | AWS 블로그는 AI/ML 이미지가 시작할 때 대부분의 파일을 읽어서 lazy loading의 이점이 작다고 설명합니다. 학습 이미지에는 parallel pull이나 미리 받기가 낫습니다 | SOCI: 컨테이너 **10s**, 첫 `import torch` 17s(다 받은 노드 2s) (15) |

## 대규모 학습 클러스터(EKS)의 권장 순서

1. **ECR을 같은 리전에 두고 VPC endpoint를 연결합니다.** NAT gateway를 피합니다. 외부 이미지는 pull through cache로 받습니다.
2. **이미지에서 모델 가중치와 데이터를 빼고**, base layer를 표준화합니다.
3. **학습 노드 그룹에 SOCI parallel pull mode를 켜고 디스크를 함께 올립니다**(gp3 1000 MiB/s, 16000 IOPS 또는 빠른 NVMe). [I2](test-scenarios.md#i2)에서 둘을 함께 쓸 때만 4.1배(257s → 62s)였고, 하나만 쓰면 효과가 없거나(SOCI만, 277s) 작았습니다(디스크만, 148s). instance store NVMe는 instance마다 성능이 달라서 직접 재 봐야 합니다(m6id.xlarge는 gp3 1000 MiB/s보다 느렸음).
4. 자주 쓰는 학습 이미지는 **EBS 스냅샷이나 DaemonSet으로 미리 받아 둡니다.** 학습 전용 노드 그룹이라면 효과가 가장 큽니다. DaemonSet은 노드가 들어온 뒤 받는 시간만큼 늦습니다. EBS snapshot은 첫 읽기가 느리므로 Fast Snapshot Restore를 함께 씁니다(EKS managed node group에서는 launch template의 `VolumeInitializationRate`가 빠짐).
5. 노드가 수백 대이고 registry 쪽 대역폭이 계속 병목이면 **Dragonfly나 Spegel 같은 P2P 배포를 추가합니다.** 노드 하나의 pull 시간은 줄지 않고([I2](test-scenarios.md#i2)), registry로 나가는 양이 줄어듭니다.
6. Kueue를 쓰면 `waitForPodsReady.timeout`을 실제 pull 시간에 맞춰 늘립니다. Volcano와 KAI는 Pod를 bind한 뒤의 pull 시간 때문에 Job을 evict하지는 않습니다. 다만 먼저 뜬 Pod가 GPU를 잡고 기다리는 것은 같습니다.

> [!TIP]
> 효과를 확인하려면 학습 Pod의 `Pulling` → `Pulled` 이벤트 시간(`kubectl describe pod`의 "Successfully pulled image ... in Xs")과 Kueue Workload의 `PodsReady` 시각을 함께 보면 됩니다. 노드별 pull 시간의 최댓값이 gang 시작 지연입니다.

## 참고자료

> [!NOTE]
> 2026-12-30에 AWS Korea 기술 블로그(`aws.amazon.com/ko/blogs/tech`)를 검색했지만, 이 문서의 주제(이미지 pull 가속, 이미지 캐싱, 모델 로딩)를 다룬 한국어 글은 찾지 못했습니다. 아래는 AWS 영어 블로그와 문서입니다. 일본어 번역이 있는 글은 함께 적었습니다.

SOCI(Seekable OCI)
- [Introducing Seekable OCI Parallel Pull mode for Amazon EKS](https://aws.amazon.com/blogs/containers/introducing-seekable-oci-parallel-pull-mode-for-amazon-eks/): parallel pull mode. 약 10GB vLLM 이미지가 1분 52.9초 → 45.1초 ([I2-5](test-scenarios.md#i2-5)~7)
- [Under the hood: Lazy Loading Container Images with Seekable OCI and AWS Fargate](https://aws.amazon.com/blogs/containers/under-the-hood-lazy-loading-container-images-with-seekable-oci-and-aws-fargate/) ([일본어](https://aws.amazon.com/jp/blogs/news/under-the-hood-lazy-loading-container-images-with-seekable-oci-and-aws-fargate/)): snapshotter와 lazy loading의 동작 원리 ([I2-15](test-scenarios.md#i2-15))
- [AWS Fargate Enables Faster Container Startup using Seekable OCI](https://aws.amazon.com/blogs/aws/aws-fargate-enables-faster-container-startup-using-seekable-oci/) ([일본어](https://aws.amazon.com/jp/blogs/news/aws-fargate-enables-faster-container-startup-using-seekable-oci/))
- [Improving Amazon ECS deployment consistency with SOCI Index Manifest v2](https://aws.amazon.com/jp/blogs/news/improving-amazon-ecs-deployment-consistency-with-soci-index-manifest-v2/) (일본어): `soci convert`로 만드는 index manifest v2
- [Reducing container cold start times using SOCI index on DLAMI and DLC](https://aws.amazon.com/blogs/machine-learning/reducing-container-cold-start-times-using-soci-index-on-dlami-and-dlc/): Deep Learning Containers에 SOCI index
- [Start Spring Boot applications faster on AWS Fargate using SOCI](https://aws.amazon.com/blogs/containers/start-spring-boot-applications-faster-on-aws-fargate-using-soci/)

미리 받아 두기(EBS snapshot, pre-pull)
- [Reduce container startup time on Amazon EKS with Bottlerocket data volume](https://aws.amazon.com/blogs/containers/reduce-container-startup-time-on-amazon-eks-with-bottlerocket-data-volume/) ([일본어](https://aws.amazon.com/jp/blogs/news/reduce-container-startup-time-on-amazon-eks-with-bottlerocket-data-volume/)): Bottlerocket data volume snapshot ([I2-14b](test-scenarios.md#i2-14b), 14c)
- [aws-samples/bottlerocket-images-cache](https://github.com/aws-samples/bottlerocket-images-cache): snapshot을 만드는 `snapshot.sh`
- [AI on EKS: Preload container images into Bottlerocket data volumes with EBS Snapshots](https://awslabs.github.io/ai-on-eks/docs/guidance/container-startup-time/accelerate-pull-process/prefecthing-images-on-br): Karpenter EC2NodeClass `blockDeviceMappings`에 snapshot 지정
- [Start Pods faster by prefetching images](https://aws.amazon.com/blogs/containers/start-pods-faster-by-prefetching-images/) ([일본어](https://aws.amazon.com/jp/blogs/news/start-pods-faster-by-prefetching-images/)): ECR push 이벤트(EventBridge) → Systems Manager로 노드에 pre-pull ([I2-11](test-scenarios.md#i2-11)과 같은 방향)
- [Speeding up Windows container launch times with EC2 Image Builder and image cache strategy](https://aws.amazon.com/blogs/containers/speeding-up-windows-container-launch-times-with-ec2-image-builder-and-image-cache-strategy/): 이미지를 넣은 custom AMI

이미지와 모델 캐싱 전반
- [Efficient image and model caching strategies for AI/ML and generative AI workloads on Amazon EKS](https://aws.amazon.com/blogs/containers/efficient-image-and-model-caching-strategies-for-ai-ml-and-generative-ai-workloads-on-amazon-eks/): Bottlerocket data volume, **AL2023 두 번째 EBS volume**, NVMe RAID0, 모델 저장소(S3, S3 Express One Zone, FSx for Lustre) 비교
- [Fast model loading for AI inference on Amazon EKS](https://aws.amazon.com/blogs/containers/fast-model-loading-for-ai-inference-on-amazon-eks/): Run:ai Model Streamer, torch.compile cache
- [Scaling LLM inference faster on Amazon EKS with NVIDIA ModelExpress and EFA](https://aws.amazon.com/blogs/containers/scaling-llm-inference-faster-on-amazon-eks-with-nvidia-modelexpress-and-efa/)

공식 문서
- [EKS best practices: AI/ML 성능(Application scaling and performance)](https://docs.aws.amazon.com/eks/latest/best-practices/aiml-performance.html), [AI/ML 스토리지](https://docs.aws.amazon.com/eks/latest/best-practices/aiml-storage.html)
- [nodeadm](https://awslabs.github.io/amazon-eks-ami/nodeadm/): `FastImagePull`, `localStorage` 설정 ([I2-4](test-scenarios.md#i2-4)~7, 15)
- [EBS Fast Snapshot Restore](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-fast-snapshot-restore.html), [EBS volume 초기화](https://docs.aws.amazon.com/ebs/latest/userguide/initalize-volume.html) ([I2-14b](test-scenarios.md#i2-14b), 14c)
- [ECR pull through cache](https://docs.aws.amazon.com/AmazonECR/latest/userguide/pull-through-cache.html) ([I2-10](test-scenarios.md#i2-10))
- [Mountpoint for Amazon S3 CSI driver](https://github.com/awslabs/mountpoint-s3-csi-driver), [FSx for Lustre](https://docs.aws.amazon.com/fsx/latest/LustreGuide/what-is.html) ([I2-17](test-scenarios.md#i2-17))
- [SageMaker: SOCI-indexed images로 processing job 시작 단축](https://docs.aws.amazon.com/sagemaker/latest/dg/processing-job-soci-indexed-images.html)
