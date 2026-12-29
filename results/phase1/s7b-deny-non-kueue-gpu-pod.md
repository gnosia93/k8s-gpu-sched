## S7b. ValidatingAdmissionPolicy로 Kueue 밖 GPU Pod 차단

manifests/kueue/04-deny-gpu-without-queue.yaml 적용 후 S7과 같은 순서로 실행한다.

11:41:13 submitted team-a/big-1 replicas=8 gpu/pod=8 prio=normal

일반 Pod 생성 시도:
```
The pods "rogue-1" is invalid: : ValidatingAdmissionPolicy 'deny-gpu-pod-without-kueue' with binding 'deny-gpu-pod-without-kueue' denied request: nvidia.com/gpu를 요청하는 Pod는 Kueue LocalQueue를 거쳐 admission되어야 합니다.
```

Kueue Job Pod의 label (Kueue가 admission 때 넣는 kueue.x-k8s.io/cluster-queue-name):
```
POD             PHASE     CQ_LABEL
big-1-0-sbxjm   Running   cq-team-a
big-1-1-b6htq   Running   cq-team-a
big-1-2-b8289   Running   cq-team-a
```
### 2026-12-29T11:41:54Z 40s 후

```
CLUSTERQUEUE  GPU_USED  GPU_BORROWED  PENDING  ADMITTED
cq-gpu-l4     0         0             0        0
cq-team-a     64        32            0        1
cq-team-b     0         0             0        0
cq-team-c     0         0             0        0

NAMESPACE  WORKLOAD         PRIORITY  STATE     REASON
team-a     job-big-1-95965  normal    Admitted  QuotaReserved=True:QuotaReserved
```

