
### 16. slim image (python:3.11-slim + torch 2.5.1 cu124 wheel) (19:48 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-slim:2.5.1-cu124`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 67s / p50 67s / 평균 67s / p90 67s / 최대 67s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **67s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 67s / p50 67s / 평균 67s / p90 67s / 최대 67s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-slim-ip-192-168-104-80 | ip-192-168-104-80 | m6i.xlarge | 2a | 66s (대기 포함 66s) | 67s |

</details>
