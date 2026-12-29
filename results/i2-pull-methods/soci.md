
### 5. SOCI parallel pull, m6i.xlarge gp3 기본값 (19:20 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 277s / p50 277s / 평균 277s / p90 277s / 최대 277s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **277s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 277s / p50 277s / 평균 277s / p90 277s / 최대 277s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-soci-ip-192-168-117-233 | ip-192-168-117-233 | m6i.xlarge | 2a | 276s | 277s |

</details>
