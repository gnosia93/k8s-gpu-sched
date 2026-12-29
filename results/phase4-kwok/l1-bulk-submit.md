## L1. Workload 2000개 일괄 제출 (팀 16개, GPU 1536장)

크기: Pod 1/2/4/8개 x GPU 8 = 50/25/15/10%, flavor H100 70% / A100 30%, 우선순위 low 30 / normal 60 / high 10%, 실행 시간 60~300초

submit start 12:58:23
submit end 12:58:47 (24s), errors=0

### 제출 시작 60s 후
```
workloads=2000 admitted_or_finished=238 pending=1762
admission latency (s): p50=23 p90=49 p99=56 max=59
admitted within 60s of submit start: 237 (4.0/s)
preempted workloads (current condition): 49 {'InClusterQueue': 20, 'InCohortReclamation': 12, 'InCohortFairSharing': 17}
kwok-a100: used=464 borrowed=72
kwok-h100: used=952 borrowed=56
```
### 제출 시작 180s 후
```
workloads=2000 admitted_or_finished=723 pending=1277
admission latency (s): p50=96 p90=153 p99=167 max=171
admitted within 60s of submit start: 216 (3.6/s)
preempted workloads (current condition): 40 {'InClusterQueue': 13, 'InCohortReclamation': 12, 'InCohortFairSharing': 15}
kwok-a100: used=504 borrowed=192
kwok-h100: used=896 borrowed=32
```
### 제출 시작 600s 후
```
workloads=2000 admitted_or_finished=1969 pending=31
admission latency (s): p50=217 p90=493 p99=577 max=596
admitted within 60s of submit start: 216 (3.6/s)
preempted workloads (current condition): 18 {'InClusterQueue': 10, 'InCohortFairSharing': 7, 'InCohortReclamation': 1}
kwok-a100: used=0 borrowed=0
kwok-h100: used=880 borrowed=472
```
