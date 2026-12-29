## G2. Kueue l4 flavor, 2노드 GPU gang Job 2개 (GPU 쿼터 2)

11:02:34 submitted g2-a (Pod 2 x L4 1)
11:02:35 submitted g2-b (Pod 2 x L4 1)

### 50s 후
```
NAME             QUEUE       RESERVED IN   ADMITTED   FINISHED   AGE
job-g2-a-48b2a   lq-gpu-l4   cq-gpu-l4     True                  51s
job-g2-b-3d9bd   lq-gpu-l4                 False                 50s

g2-a-0-cmpxz Running ip-192-168-163-30.ap-northeast-2.compute.internal
g2-a-1-t88xc Running ip-192-168-173-95.ap-northeast-2.compute.internal

pod/g2-a-0-cmpxz:
11:02:41 index=0 node=ip-192-168-163-30.ap-northeast-2.compute.internal rendezvous done after 0s
NVIDIA L4, GPU-3c0f80b7-a2f8-2432-cef0-ce694b094237, 23034 MiB
pod/g2-a-1-t88xc:
11:02:42 index=1 node=ip-192-168-173-95.ap-northeast-2.compute.internal rendezvous done after 6s
NVIDIA L4, GPU-2c4741aa-e5a4-6a5c-69d5-203fdae2f924, 23034 MiB
```

### 110s 후 (g2-a 종료 후)
```
NAME             QUEUE       RESERVED IN   ADMITTED   FINISHED   AGE
job-g2-a-48b2a   lq-gpu-l4   cq-gpu-l4     True       True       2m3s
job-g2-b-3d9bd   lq-gpu-l4   cq-gpu-l4     True                  2m2s

g2-a-0-cmpxz Completed ip-192-168-163-30.ap-northeast-2.compute.internal
g2-a-1-t88xc Completed ip-192-168-173-95.ap-northeast-2.compute.internal
g2-b-0-hsvtm Running ip-192-168-163-30.ap-northeast-2.compute.internal
g2-b-1-4qgzn Running ip-192-168-173-95.ap-northeast-2.compute.internal
```
