
### 11. DaemonSet pre-pull 뒤 학습 Pod 시작 (19:58 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 0s / p50 0s / 평균 0s / p90 0s / 최대 0s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **0s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 0s / p50 0s / 평균 0s / p90 0s / 최대 0s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-ds-ip-192-168-108-140 | ip-192-168-108-140 | m6i.xlarge | 2a | 0s (already present) | 0s |

</details>

### DaemonSet Pod 기록 (manifests/i2/prepull-daemonset.yaml을 먼저 배포하고 node group i2-ds를 만듦)

```
node created: 2026-12-29T19:53:06Z
node Ready:   2026-12-29T19:53:16Z
ds pod created: 2026-12-29T19:53:06Z
init finished:  2026-12-29T19:57:48Z
2026-12-29T19:53:17Z   Pulling  Pulling image ".../i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2"
2026-12-29T19:57:47Z   Pulled   Successfully pulled image ".../i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2" in 4m30.421s (4m30.421s including waiting). Image size: 10213900048 bytes.
```

- 노드가 Ready가 된 1초 뒤 받기 시작했고 270초 걸렸습니다. 위 측정(학습 Pod 0s)은 그 뒤에 했습니다.
