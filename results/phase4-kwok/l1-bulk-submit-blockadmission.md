## L1. Workload 2000개 일괄 제출 (팀 16개, GPU 1536장)

크기: Pod 1/2/4/8개 x GPU 8 = 50/25/15/10%, flavor H100 70% / A100 30%, 우선순위 low 30 / normal 60 / high 10%, 실행 시간 60~300초

submit start 12:43:29
submit end 12:44:18 (49s), errors=0

### 제출 시작 60s 후
```
workloads=2000 admitted_or_finished=2 pending=1998
admission latency (s): p50=0 p90=19 p99=19 max=19
admitted within 60s of submit start: 2 (0.0/s)
preempted workloads (current condition): 0 {}
kwok-a100: used=0 borrowed=0
kwok-h100: used=72 borrowed=0
```
### 제출 시작 180s 후
```
workloads=2000 admitted_or_finished=9 pending=1991
admission latency (s): p50=134 p90=161 p99=172 max=172
admitted within 60s of submit start: 2 (0.0/s)
preempted workloads (current condition): 0 {}
kwok-a100: used=0 borrowed=0
kwok-h100: used=16 borrowed=0
```
### 제출 시작 600s 후
```
workloads=2000 admitted_or_finished=54 pending=1946
admission latency (s): p50=328 p90=535 p99=580 max=586
admitted within 60s of submit start: 2 (0.0/s)
preempted workloads (current condition): 0 {}
kwok-a100: used=0 borrowed=0
kwok-h100: used=8 borrowed=0
```
