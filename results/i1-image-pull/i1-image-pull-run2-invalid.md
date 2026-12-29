## I1. 큰 학습 이미지 다운로드 시간 (노드 1대 vs 8대 동시 vs 미리 받아 둔 경우)

- 이미지: `public.ecr.aws/deep-learning-containers/pytorch-training:2.10.0-gpu-py313-cu130-ubuntu22.04-ec2`
- 노드: m5.xlarge 8대(AZ 2a 3대, 2b 3대, 2d 2대), EKS AL2023 기본 containerd(SOCI parallel pull 설정 안 함), registry는 public ECR, NAT gateway 1개(AZ 2a) 경유
- Pod는 `nodeName`으로 노드에 바로 놓아 스케줄러 영향을 뺐다

### 각 노드에서 이미지 삭제
```
ip-192-168-100-32: purged
ip-192-168-102-228: purged
ip-192-168-116-51: purged
ip-192-168-134-217: purged
ip-192-168-140-77: purged
ip-192-168-155-139: purged
ip-192-168-175-176: purged
ip-192-168-187-155: purged
```

### I1a. 노드 1대만 받을 때

| Pod | 노드 | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|
| i1a-ip-192-168-100-32 | ip-192-168-100-32 | 1s | 2s |

**최소 2s / 평균 2s / 최대 2s** (gang 시작 지연 = 최대값)

```
ip-192-168-100-32: purged
ip-192-168-102-228: purged
ip-192-168-116-51: purged
ip-192-168-134-217: purged
ip-192-168-140-77: purged
ip-192-168-155-139: purged
ip-192-168-175-176: purged
ip-192-168-187-155: purged
```

### I1b. 노드 8대가 동시에 받을 때

| Pod | 노드 | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|
| i1b-ip-192-168-100-32 | ip-192-168-100-32 | 1s | 2s |
| i1b-ip-192-168-102-228 | ip-192-168-102-228 | 1s | 2s |
| i1b-ip-192-168-116-51 | ip-192-168-116-51 | 1s | 2s |
| i1b-ip-192-168-134-217 | ip-192-168-134-217 | 1s | 2s |
| i1b-ip-192-168-140-77 | ip-192-168-140-77 | 1s | 2s |
| i1b-ip-192-168-155-139 | ip-192-168-155-139 | 1s | 3s |
| i1b-ip-192-168-175-176 | ip-192-168-175-176 | 1s | 2s |
| i1b-ip-192-168-187-155 | ip-192-168-187-155 | 1s | 2s |

**최소 2s / 평균 2s / 최대 3s** (gang 시작 지연 = 최대값)

### I1c. 이미지를 받아 둔 노드 8대에서 다시 시작 (pre-pull 효과)

| Pod | 노드 | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|
| i1c-ip-192-168-100-32 | ip-192-168-100-32 | 0s (already present) | 1s |
| i1c-ip-192-168-102-228 | ip-192-168-102-228 | 0s (already present) | 1s |
| i1c-ip-192-168-116-51 | ip-192-168-116-51 | 0s (already present) | 0s |
| i1c-ip-192-168-134-217 | ip-192-168-134-217 | 0s (already present) | 1s |
| i1c-ip-192-168-140-77 | ip-192-168-140-77 | 0s (already present) | 1s |
| i1c-ip-192-168-155-139 | ip-192-168-155-139 | 0s (already present) | 0s |
| i1c-ip-192-168-175-176 | ip-192-168-175-176 | 0s (already present) | 1s |
| i1c-ip-192-168-187-155 | ip-192-168-187-155 | 0s (already present) | 1s |

**최소 0s / 평균 1s / 최대 1s** (gang 시작 지연 = 최대값)
### I1a 재측정: 노드 1대만 받을 때 (ip-192-168-134-217.ap-northeast-2.compute.internal)

```
ip-192-168-100-32: purged
ip-192-168-102-228: purged
ip-192-168-116-51: purged
ip-192-168-134-217: purged
ip-192-168-140-77: purged
ip-192-168-155-139: purged
ip-192-168-175-176: purged
ip-192-168-187-155: purged
```

| Pod | 노드 | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |
|---|---|---|---|
| i1a2-ip-192-168-134-217 | ip-192-168-134-217 | 1s | 2s |

**최소 2s / 평균 2s / 최대 2s** (gang 시작 지연 = 최대값)
