
### 15. SOCI lazy loading (index manifest v2), m6i.xlarge gp3 기본값 (20:04 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-soci`
- 노드: m6i.xlarge ap-northeast-2a 

- pod/i2-soci-lazy-ip-192-168-113-4 컨테이너 시작 후 `python -c "import torch, torch.nn; print(torch.__version__)"` 실행: **17.1s**
- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 10s / p50 10s / 평균 10s / p90 10s / 최대 10s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **10s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 10s / p50 10s / 평균 10s / p90 10s / 최대 10s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-soci-lazy-ip-192-168-113-4 | ip-192-168-113-4 | m6i.xlarge | 2a | 8s (대기 포함 8s) | 10s |

</details>

### 15 비교: 이미지를 다 받아 둔 노드(DaemonSet pre-pull)에서 같은 명령 (20:07 UTC)

- 이미지: `499514681453.dkr.ecr.ap-northeast-2.amazonaws.com/i2/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`
- 노드: m6i.xlarge ap-northeast-2a 

- pod/i2-ds-ip-192-168-108-140 컨테이너 시작 후 `python -c "import torch, torch.nn; print(torch.__version__)"` 실행: **2.1s**
- Pod 1개, 컨테이너 시작 1개
- Pod 생성 → 컨테이너 시작: **최소 1s / p50 1s / 평균 1s / p90 1s / 최대 1s**
- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **1s**

| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |
|---|---|---|
| m6i.xlarge 2a | 1 | 최소 1s / p50 1s / 평균 1s / p90 1s / 최대 1s |

<details><summary>Pod별 결과</summary>

| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|---|---|
| i2-ds-ip-192-168-108-140 | ip-192-168-108-140 | m6i.xlarge | 2a | 0s (already present) | 1s |

</details>

### lazy loading 확인 (측정 뒤 같은 이미지로 Pod를 다시 띄우고 노드에서)

```
mount | grep -c fuse            → 15 (fusectl 1 + layer별 fuse.rawBridge 14)
soci on /var/lib/soci-snapshotter-grpc/snapshotter/snapshots/74/fs type fuse.rawBridge (rw,nosuid,nodev,relatime,user_id=0,group_id=0,allow_other,max_read=131072)
du -sh /var/lib/soci-snapshotter-grpc → 22G (컨테이너가 뜬 뒤 백그라운드로 나머지를 받음)
journalctl -u soci-snapshotter: "fetching SOCI index from remote registry" digest sha256:0987d8a3...
```

- SOCI index: [soci-convert.txt](soci-convert.txt). 10MiB보다 큰 layer 14개에 ztoc를 만들었고 작은 layer 29개는 건너뛰었습니다. pull 265s, convert 208s, push 3s.
