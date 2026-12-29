
### 12a. Spegel, 첫 노드(registry에서 받음) (19:26 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 260s / p50 260s / 평균 260s / p90 260s / 최대 260s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **260s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 260s / p50 260s / 평균 260s / p90 260s / 최대 260s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-spegel-a-ip-192-168-116-161 | ip-192-168-116-161 | m6i.xlarge | 2a | 259s (대기 포함 259s) | 260s |

</details>

### 12b. Spegel, 두 번째 노드(첫 노드에게서 받음) (19:31 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 254s / p50 254s / 평균 254s / p90 254s / 최대 254s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **254s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 254s / p50 254s / 평균 254s / p90 254s / 최대 254s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-spegel-b-ip-192-168-124-197 | ip-192-168-124-197 | m6i.xlarge | 2a | 254s (대기 포함 254s) | 254s |

</details>

### Spegel metric (측정 뒤, 노드별 Spegel Pod의 :9090/metrics)

```
== 첫 노드(i2-spegel-a)
spegel_advertised_keys 117
spegel_mirror_requests_total{cache="miss",registry="499514681453.dkr.ecr.ap-northeast-2.amazonaws.com"} 46
== 둘째 노드(i2-spegel-b)
spegel_advertised_keys 122
spegel_mirror_requests_total{cache="hit",registry="499514681453.dkr.ecr.ap-northeast-2.amazonaws.com"} 46
```
