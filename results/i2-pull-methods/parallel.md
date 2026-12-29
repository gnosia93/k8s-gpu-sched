
### 9. 큰 이미지 2개 Pod, 병렬 pull(EKS AL2023 기본값) (19:25 UTC)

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
| i2-parallel-ip-192-168-103-71 | ip-192-168-103-71 | m6i.xlarge | 2a | 259s (대기 포함 259s) + 227s (대기 포함 227s) | 486s |

</details>

### 9b. 큰 이미지 1개짜리 Pod 2개, 병렬 pull(기본값) (19:58 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2` + `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-inference:2.6.0-gpu-py312-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 2개, 컨테이너 시작 2개
- Pod 생성 → 컨테이너 시작: **최소 421s / p50 421s / 평균 486s / p90 550s / 최대 550s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **550s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 2 | 최소 421s / p50 421s / 평균 486s / p90 550s / 최대 550s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-parallel-2-ip-192-168-101-68 | ip-192-168-101-68 | m6i.xlarge | 2a | 420s (대기 포함 420s) | 421s |
| i2-parallel-ip-192-168-101-68 | ip-192-168-101-68 | m6i.xlarge | 2a | 549s (대기 포함 549s) | 550s |

</details>
