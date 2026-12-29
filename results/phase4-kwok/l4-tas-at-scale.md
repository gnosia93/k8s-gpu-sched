## L4. 대규모 TAS: required=rack Job 300개

rack 하나 = 노드 4대 = GPU 32장. Pod 1/2/4개 Job은 rack 하나에 들어가고, Pod 8개(64장) Job은 rack 하나에 안 들어가므로 Pending이어야 한다.

```
workloads=300 admitted_or_finished=265 pending=35
admission latency (s): p50=12 p90=29 p99=38 max=40
admitted within 60s of submit start: 265 (4.4/s)
preempted workloads (current condition): 0 {}
jobs with pods placed: 265
jobs spanning >1 rack (위반): 2
pods per job distribution: 1pod=145, 2pod=72, 4pod=48
pending by topology: 9
```

### rack 위반 Job 상세 (2개)

#### kwok-team-04/w00203

| Pod | 노드 | rack | phase | 생성 | 삭제 표시 |
|---|---|---|---|---|---|
| w00203-0-hj4xs | kwok-h100-b0-r4-n0 | h100-b0-r4 | Succeeded | 2026-12-29T16:29:38Z |  |
| w00203-1-nb76f | kwok-h100-b3-r5-n2 | h100-b3-r5 | Succeeded | 2026-12-29T16:29:39Z |  |

- Workload job-w00203-58dc4 topologyAssignment: `[{"levels": ["kubernetes.io/hostname"], "slices": [{"domainCount": 2, "podCounts": {"universal": 1}, "valuesPerLevel": [{"individual": {"prefix": "kwok-h100-b3-r5-n", "roots": ["1", "2"]}}]}]}]`
- condition QuotaReserved=True reason=QuotaReserved at 2026-12-29T16:29:40Z: Quota reserved in ClusterQueue cq-kwok-04
- condition Evicted=False reason=QuotaReserved at 2026-12-29T16:29:40Z: Previously: Preempted to accommodate a workload (UID: 678cbc93-e7e3-4c3a-a2a9-5fc1565076ec, JobUID: 03cbad19-f1a7-4a6a-bd29-d016c986a91e) due to Fair Sharing wi
- condition Admitted=True reason=Admitted at 2026-12-29T16:29:40Z: The workload is admitted
- condition Preempted=False reason=QuotaReserved at 2026-12-29T16:29:40Z: Previously: Preempted to accommodate a workload (UID: 678cbc93-e7e3-4c3a-a2a9-5fc1565076ec, JobUID: 03cbad19-f1a7-4a6a-bd29-d016c986a91e) due to Fair Sharing wi
- condition Requeued=True reason=Preempted at 2026-12-29T16:29:40Z: Preempted to accommodate a workload (UID: 678cbc93-e7e3-4c3a-a2a9-5fc1565076ec, JobUID: 03cbad19-f1a7-4a6a-bd29-d016c986a91e) due to Fair Sharing within the coh
- condition Finished=True reason=Succeeded at 2026-12-29T16:29:54Z: Reached expected number of succeeded pods
- condition PodsReady=True reason=Started at 2026-12-29T16:29:48Z: All pods reached readiness and the workload is running
- eviction: {'count': 1, 'reason': 'Preempted', 'underlyingCause': ''}

#### kwok-team-14/w00205

| Pod | 노드 | rack | phase | 생성 | 삭제 표시 |
|---|---|---|---|---|---|
| w00205-0-l592c | kwok-h100-b3-r1-n0 | h100-b3-r1 | Succeeded | 2026-12-29T16:29:39Z |  |
| w00205-1-tgzlb | kwok-h100-b3-r2-n3 | h100-b3-r2 | Succeeded | 2026-12-29T16:29:40Z |  |

- Workload job-w00205-93bf8 topologyAssignment: `[{"levels": ["kubernetes.io/hostname"], "slices": [{"domainCount": 2, "podCounts": {"universal": 1}, "valuesPerLevel": [{"individual": {"prefix": "kwok-h100-b3-r2-n", "roots": ["2", "3"]}}]}]}]`
- condition QuotaReserved=True reason=QuotaReserved at 2026-12-29T16:29:40Z: Quota reserved in ClusterQueue cq-kwok-14
- condition Evicted=False reason=QuotaReserved at 2026-12-29T16:29:40Z: Previously: Preempted to accommodate a workload (UID: 3a4de31d-0b10-4b65-bd35-48f766ca50f6, JobUID: 4b97e42f-a0e4-41b0-9a55-0fcfe14aeb55) due to reclamation wit
- condition Admitted=True reason=Admitted at 2026-12-29T16:29:40Z: The workload is admitted
- condition Preempted=False reason=QuotaReserved at 2026-12-29T16:29:40Z: Previously: Preempted to accommodate a workload (UID: 3a4de31d-0b10-4b65-bd35-48f766ca50f6, JobUID: 4b97e42f-a0e4-41b0-9a55-0fcfe14aeb55) due to reclamation wit
- condition Requeued=True reason=Preempted at 2026-12-29T16:29:39Z: Preempted to accommodate a workload (UID: 3a4de31d-0b10-4b65-bd35-48f766ca50f6, JobUID: 4b97e42f-a0e4-41b0-9a55-0fcfe14aeb55) due to reclamation within the coho
- condition Finished=True reason=Succeeded at 2026-12-29T16:29:55Z: Reached expected number of succeeded pods
- condition PodsReady=True reason=Started at 2026-12-29T16:29:49Z: All pods reached readiness and the workload is running
- eviction: {'count': 2, 'reason': 'Preempted', 'underlyingCause': ''}

