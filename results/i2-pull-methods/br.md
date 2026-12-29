
### 14. Bottlerocket, 이미지 캐시 없음 (19:25 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 230s / p50 230s / 평균 230s / p90 230s / 최대 230s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **230s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 230s / p50 230s / 평균 230s / p90 230s / 최대 230s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-br-ip-192-168-113-230 | ip-192-168-113-230 | m6i.xlarge | 2a | 229s (대기 포함 229s) | 230s |

</details>

### 14c. Bottlerocket + snapshot data volume + volume initialization rate 300 MiB/s (20:24 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`

### 14b. Bottlerocket + 이미지 든 EBS snapshot data volume (lazy load) (20:24 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- 노드: m6i.xlarge ap-northeast-2a 

- pod/i2-br-snap-ip-192-168-106-65 컨테이너 시작 후 `python -c "import torch, torch.nn; print(torch.__version__)"` 실행: **75.3s**
- pod/i2-br-snap-init-ip-192-168-110-14 컨테이너 시작 후 `python -c "import torch, torch.nn; print(torch.__version__)"` 실행: **75.3s**
- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 5s / p50 5s / 평균 5s / p90 5s / 최대 5s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **5s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 5s / p50 5s / 평균 5s / p90 5s / 최대 5s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-br-snap-ip-192-168-106-65 | ip-192-168-106-65 | m6i.xlarge | 2a | 0s (already present) | 5s |

</details>
- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 5s / p50 5s / 평균 5s / p90 5s / 최대 5s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **5s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 5s / p50 5s / 평균 5s / p90 5s / 최대 5s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-br-snap-init-ip-192-168-110-14 | ip-192-168-110-14 | m6i.xlarge | 2a | 0s (already present) | 5s |

</details>

### 14c. Bottlerocket + snapshot data volume + Fast Snapshot Restore(AZ 2a) (20:33 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- pod/i2-br-snap-init-ip-192-168-124-20 컨테이너 시작 후 `python -c "import torch, torch.nn; print(torch.__version__)"` 실행: **38.4s**
- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 3s / p50 3s / 평균 3s / p90 3s / 최대 3s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **3s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 3s / p50 3s / 평균 3s / p90 3s / 최대 3s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-br-snap-init-ip-192-168-124-20 | ip-192-168-124-20 | m6i.xlarge | 2a | 0s (already present) | 3s |

</details>

### 14c 재측정: Bottlerocket + snapshot data volume + Fast Snapshot Restore(enabled 뒤 새 노드) (20:37 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- pod/i2-br-snap-init-ip-192-168-113-53 컨테이너 시작 후 `python -c "import torch, torch.nn; print(torch.__version__)"` 실행: **6.2s**
- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 0s / p50 0s / 평균 0s / p90 0s / 최대 0s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **0s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 0s / p50 0s / 평균 0s / p90 0s / 최대 0s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-br-snap-init-ip-192-168-113-53 | ip-192-168-113-53 | m6i.xlarge | 2a | 0s (already present) | 0s |

</details>

### 참고: volume 상태 (describe-volumes, describe-volume-status)

- 14b, 14c 첫 실행 노드(launch template에 `VolumeInitializationRate: 300`): `VolumeInitializationRate` 없음, `InitializationType: default`, 측정 시점 진행률 13%, 16%. EKS가 복사한 launch template에 이 값이 빠져 있었다
- 14c(20:33 UTC): FSR `enabled`(20:32:20) 23초 뒤에 만든 volume이었지만 `FastRestored` 값이 비어 있고 `InitializationType: default`였다. FSR이 적용되지 않은 것으로 본다
- 14c 재측정: `FastRestored: True`, `InitializationType: default`, 진행률 100%
- 14b 결과 두 줄(75.3s)은 14b와 14c 첫 실행을 동시에 돌려 같은 파일에 함께 쓴 것이다(위 줄이 14b, 아래 줄이 14c 첫 실행 노드)
