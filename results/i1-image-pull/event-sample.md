## Pod 하나의 event와 status 시각 (샘플)

- 날짜: 2026-12-30, 로컬 kind 클러스터(Kubernetes v1.37.0), I1과 같은 방식(Pod `spec.nodeName` 지정)
- 이미지: `public.ecr.aws/docker/library/python:3.12`(401MB). I1의 10.2GB 이미지가 아니라 시간은 짧지만, 찍히는 event와 필드는 같습니다
- 비교로 `nodeName` 없이 만든 Pod(스케줄러가 노드를 고름, 이미지는 이미 노드에 있음)도 띄웠습니다

### 1. `nodeName` 지정 (I1 방식)

`kubectl get events --field-selector involvedObject.name=pull-sample`

```text
TIME                   REASON    FROM      MESSAGE
2026-12-30T07:01:04Z   Pulling   kubelet   Pulling image "public.ecr.aws/docker/library/python:3.12"
2026-12-30T07:01:37Z   Pulled    kubelet   Successfully pulled image "public.ecr.aws/docker/library/python:3.12" in 32.432s (32.432s including waiting). Image size: 401448401 bytes.
2026-12-30T07:01:37Z   Created   kubelet   Container created
2026-12-30T07:01:37Z   Started   kubelet   Container started
```

`kubectl get pod pull-sample -o json`(일부)

```json
{
  "creationTimestamp": "2026-12-30T07:01:04Z",
  "nodeName": "ev-sample-control-plane",
  "conditions": [
    {"type": "PodReadyToStartContainers", "lastTransitionTime": "2026-12-30T07:01:04Z"},
    {"type": "Initialized",               "lastTransitionTime": "2026-12-30T07:01:04Z"},
    {"type": "Ready",                     "lastTransitionTime": "2026-12-30T07:01:37Z"},
    {"type": "ContainersReady",           "lastTransitionTime": "2026-12-30T07:01:37Z"},
    {"type": "PodScheduled",              "lastTransitionTime": "2026-12-30T07:01:04Z"}
  ],
  "containerStatuses": [{"name": "c", "state": {"running": {"startedAt": "2026-12-30T07:01:37Z"}}}]
}
```

### 2. 스케줄러가 노드를 고름 (비교)

```text
TIME                   REASON      FROM                MESSAGE
2026-12-30T07:01:47Z   Scheduled   default-scheduler   Successfully assigned default/sched-sample to ev-sample-control-plane
2026-12-30T07:01:48Z   Pulled      kubelet             Container image "public.ecr.aws/docker/library/python:3.12" already present on machine and can be accessed by the pod
2026-12-30T07:01:48Z   Created     kubelet             Container created
2026-12-30T07:01:48Z   Started     kubelet             Container started
```
