## F1. fragmentation: kueue-notas

단일 Pod Job 24개(GPU 1 2 4 1 1 2 4 1 1 2 4 1 1 2 4 1 1 2 4 1 1 2 4 1, 합계 48)를 제출한 뒤 GPU 8장짜리 Job 2개를 제출한다.

12:35:35 small Job 24개 제출

### small Job 배치 후 노드별 GPU

```
NODE                                                GPU_USED  GPU_FREE
ip-192-168-100-32.ap-northeast-2.compute.internal   7         1
ip-192-168-102-228.ap-northeast-2.compute.internal  8         0
ip-192-168-116-51.ap-northeast-2.compute.internal   2         6
ip-192-168-134-217.ap-northeast-2.compute.internal  8         0
ip-192-168-140-77.ap-northeast-2.compute.internal   1         7
ip-192-168-155-139.ap-northeast-2.compute.internal  6         2
ip-192-168-175-176.ap-northeast-2.compute.internal  8         0
ip-192-168-187-155.ap-northeast-2.compute.internal  8         0
```

small Pod Running: 24/24, GPU 8장이 모두 빈 노드: **0대**

12:36:37 GPU 8장 Job 2개 제출

### big Job 제출 60s 후

```
NODE                                                GPU_USED  GPU_FREE
ip-192-168-100-32.ap-northeast-2.compute.internal   7         1
ip-192-168-102-228.ap-northeast-2.compute.internal  8         0
ip-192-168-116-51.ap-northeast-2.compute.internal   2         6
ip-192-168-134-217.ap-northeast-2.compute.internal  8         0
ip-192-168-140-77.ap-northeast-2.compute.internal   1         7
ip-192-168-155-139.ap-northeast-2.compute.internal  6         2
ip-192-168-175-176.ap-northeast-2.compute.internal  8         0
ip-192-168-187-155.ap-northeast-2.compute.internal  8         0

POD                PHASE     NODE
f1-big-1-0-4wfrz   Pending   <none>
```

**결과: big Pod Running 0/2** (빈 GPU는 16장)
