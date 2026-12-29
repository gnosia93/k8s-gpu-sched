## G3. GPU 공유

### G3a. time-slicing (노드 A: ip-192-168-163-30.ap-northeast-2.compute.internal)

```
NODE                                                ALLOCATABLE_GPU   REPLICAS_LABEL   SHARING
ip-192-168-163-30.ap-northeast-2.compute.internal   4                 4                time-slicing
ip-192-168-173-95.ap-northeast-2.compute.internal   0                 1                none
```

Pod 4개 (각각 nvidia.com/gpu: 1 요청):
```
ts-1: Running ip-192-168-163-30.ap-northeast-2.compute.internal | NVIDIA L4, GPU-3c0f80b7-a2f8-2432-cef0-ce694b094237
ts-2: Running ip-192-168-163-30.ap-northeast-2.compute.internal | NVIDIA L4, GPU-3c0f80b7-a2f8-2432-cef0-ce694b094237
ts-3: Running ip-192-168-163-30.ap-northeast-2.compute.internal | NVIDIA L4, GPU-3c0f80b7-a2f8-2432-cef0-ce694b094237
ts-4: Running ip-192-168-163-30.ap-northeast-2.compute.internal | NVIDIA L4, GPU-3c0f80b7-a2f8-2432-cef0-ce694b094237
```

### G3b. KAI fractional GPU (노드 B: ip-192-168-173-95.ap-northeast-2.compute.internal)

Pod 2개 (각각 gpu-fraction: 0.5, nvidia.com/gpu 요청 없음):
```
frac-1: Running ip-192-168-173-95.ap-northeast-2.compute.internal | NVIDIA L4, GPU-2c4741aa-e5a4-6a5c-69d5-203fdae2f924 CUDA_VISIBLE=void 
frac-2: Running ip-192-168-173-95.ap-northeast-2.compute.internal | NVIDIA L4, GPU-2c4741aa-e5a4-6a5c-69d5-203fdae2f924 CUDA_VISIBLE=void 

KAI reservation pod:
kai-resource-reservation gpu-reservation-41a4966f3dad8278 Running ip-192-168-173-95.ap-northeast-2.compute.internal
```
