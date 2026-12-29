
### 8. 큰 이미지 2개 Pod, serializeImagePulls: true (19:25 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2` + `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-inference:2.6.0-gpu-py312-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 486s / p50 486s / 평균 486s / p90 486s / 최대 486s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **486s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 486s / p50 486s / 평균 486s / p90 486s / 최대 486s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-serial-ip-192-168-121-220 | ip-192-168-121-220 | m6i.xlarge | 2a | 256s (대기 포함 256s) + 229s (대기 포함 229s) | 486s |

</details>

### 8b. 큰 이미지 1개짜리 Pod 2개, serializeImagePulls: true (19:58 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2` + `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-inference:2.6.0-gpu-py312-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 2개, 컨테이너 시작 2개
- Pod 생성 → 컨테이너 시작: **최소 260s / p50 260s / 평균 374s / p90 488s / 최대 488s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **489s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 2 | 최소 260s / p50 260s / 평균 374s / p90 488s / 최대 488s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-serial-2-ip-192-168-113-146 | ip-192-168-113-146 | m6i.xlarge | 2a | 229s (대기 포함 487s) | 488s |
| i2-serial-ip-192-168-113-146 | ip-192-168-113-146 | m6i.xlarge | 2a | 259s (대기 포함 259s) | 260s |

</details>
