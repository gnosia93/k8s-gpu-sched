
### 13a. Dragonfly, 첫 노드 (19:48 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 363s / p50 363s / 평균 363s / p90 363s / 최대 363s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **363s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 363s / p50 363s / 평균 363s / p90 363s / 최대 363s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-df-a-ip-192-168-96-89 | ip-192-168-96-89 | m6i.xlarge | 2a | 362s (대기 포함 362s) | 363s |

</details>

### 13b. Dragonfly, 두 번째 노드 (19:55 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 428s / p50 428s / 평균 428s / p90 428s / 최대 428s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **428s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 428s / p50 428s / 평균 428s / p90 428s / 최대 428s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-df-b-ip-192-168-117-188 | ip-192-168-117-188 | m6i.xlarge | 2a | 428s (대기 포함 428s) | 428s |

</details>

### Dragonfly metric (측정 뒤, dfdaemon :4002/metrics)

```
== 첫 노드(i2-df-a) client
dragonfly_client_download_traffic{type="BACK_TO_SOURCE"} 109226766
dragonfly_client_download_traffic{type="REMOTE_PEER"} 10404467072
dragonfly_client_upload_traffic 10072194792
== 둘째 노드(i2-df-b) client
dragonfly_client_download_traffic{type="BACK_TO_SOURCE"} 107019905
dragonfly_client_download_traffic{type="REMOTE_PEER"} 10404456927
dragonfly_client_upload_traffic 42855159
== seed client(system 노드)
dragonfly_client_download_traffic{type="BACK_TO_SOURCE"} 10404467072
dragonfly_client_upload_traffic 10693874048
```

- registry(ECR)에서는 seed client만 10.4GB를 받았습니다. 첫 노드는 seed client에게서, 둘째 노드는 주로 첫 노드에게서 받았습니다(첫 노드 upload 10.07GB).
- 첫 노드의 `BACK_TO_SOURCE` 약 109MB는 측정 전에 받은 다른 작은 이미지(busybox 등)로 보입니다.
