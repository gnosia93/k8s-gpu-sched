## I1 재측정 (cold 이미지)

- run1의 purge가 containerd content를 지우지 못해서, 노드에 한 번도 받은 적 없는 이미지로 다시 쟀다
- 노드: m5.xlarge 8대(AZ 2a 3대, 2b 3대, 2d 2대), gp3 80GB(3000 IOPS, 125 MiB/s), EKS AL2023 기본 containerd, public ECR, NAT gateway 1개(AZ 2a)

### I1b. 노드 8대가 동시에 받을 때

- 이미지: `public.ecr.aws/deep-learning-containers/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`

| Pod | 노드 | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|
| i1b-ip-192-168-100-32 | ip-192-168-100-32 | 375s | 376s |
| i1b-ip-192-168-102-228 | ip-192-168-102-228 | 376s | 378s |
| i1b-ip-192-168-116-51 | ip-192-168-116-51 | 380s | 381s |
| i1b-ip-192-168-134-217 | ip-192-168-134-217 | 372s | 374s |
| i1b-ip-192-168-140-77 | ip-192-168-140-77 | 376s | 378s |
| i1b-ip-192-168-155-139 | ip-192-168-155-139 | 378s | 378s |
| i1b-ip-192-168-175-176 | ip-192-168-175-176 | 372s | 374s |
| i1b-ip-192-168-187-155 | ip-192-168-187-155 | 372s | 374s |

**최소 374s / 평균 377s / 최대 381s** (gang 시작 지연 = 최대값)

### I1c. 같은 노드 8대에서 다시 시작 (pre-pull 효과)

| Pod | 노드 | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|
| i1c-ip-192-168-100-32 | ip-192-168-100-32 | 0s (already present) | 0s |
| i1c-ip-192-168-102-228 | ip-192-168-102-228 | 0s (already present) | 1s |
| i1c-ip-192-168-116-51 | ip-192-168-116-51 | 0s (already present) | 1s |
| i1c-ip-192-168-134-217 | ip-192-168-134-217 | 0s (already present) | 0s |
| i1c-ip-192-168-140-77 | ip-192-168-140-77 | 0s (already present) | 1s |
| i1c-ip-192-168-155-139 | ip-192-168-155-139 | 0s (already present) | 1s |
| i1c-ip-192-168-175-176 | ip-192-168-175-176 | 0s (already present) | 0s |
| i1c-ip-192-168-187-155 | ip-192-168-187-155 | 0s (already present) | 1s |

**최소 0s / 평균 1s / 최대 1s** (gang 시작 지연 = 최대값)

### I1a. 노드 1대만 받을 때 (AZ마다 1대, 한 번에 1대씩)

- 이미지: `public.ecr.aws/deep-learning-containers/pytorch-inference:2.6.0-gpu-py312-cu124-ubuntu22.04-ec2` (I1b와 다른 새 이미지)

#### ip-192-168-100-32 (ap-northeast-2a)

| Pod | 노드 | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|
| i1a-ip-192-168-100-32-ip-192-168-100-32 | ip-192-168-100-32 | 296s | 297s |

**최소 297s / 평균 297s / 최대 297s** (gang 시작 지연 = 최대값)

#### ip-192-168-134-217 (ap-northeast-2b)

| Pod | 노드 | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|
| i1a-ip-192-168-134-217-ip-192-168-134-217 | ip-192-168-134-217 | 219s | 221s |

**최소 221s / 평균 221s / 최대 221s** (gang 시작 지연 = 최대값)

#### ip-192-168-175-176 (ap-northeast-2d)

| Pod | 노드 | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|
| i1a-ip-192-168-175-176-ip-192-168-175-176 | ip-192-168-175-176 | 221s | 222s |

**최소 222s / 평균 222s / 최대 222s** (gang 시작 지연 = 최대값)

