
### 4. m6id.xlarge, NVMe RAID0 (19:20 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6id.xlarge ap-northeast-2a 

- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 195s / p50 195s / 평균 195s / p90 195s / 최대 195s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **195s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6id.xlarge 2a | 1 | 최소 195s / p50 195s / 평균 195s / p90 195s / 최대 195s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-nvme-ip-192-168-98-189 | ip-192-168-98-189 | m6id.xlarge | 2a | 194s | 195s |

</details>
