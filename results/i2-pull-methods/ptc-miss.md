
### 10a. ECR pull through cache, 캐시 miss(첫 pull) (19:25 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/ecr-public/deep-learning-containers/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 255s / p50 255s / 평균 255s / p90 255s / 최대 255s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **255s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 255s / p50 255s / 평균 255s / p90 255s / 최대 255s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-ptc-miss-ip-192-168-107-137 | ip-192-168-107-137 | m6i.xlarge | 2a | 254s (대기 포함 254s) | 255s |

</details>

### 10b. ECR pull through cache, 캐시 hit(miss 측정 뒤 새 노드) (19:51 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/ecr-public/deep-learning-containers/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 264s / p50 264s / 평균 264s / p90 264s / 최대 264s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **264s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 264s / p50 264s / 평균 264s / p90 264s / 최대 264s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-ptc-hit-ip-192-168-96-185 | ip-192-168-96-185 | m6i.xlarge | 2a | 263s (대기 포함 263s) | 264s |

</details>
