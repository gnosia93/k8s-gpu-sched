## L4. 대규모 TAS: required=rack Job 300개

rack 하나 = 노드 4대 = GPU 32장. Pod 1/2/4개 Job은 rack 하나에 들어가고, Pod 8개(64장) Job은 rack 하나에 안 들어가므로 Pending이어야 한다.

```
workloads=300 admitted_or_finished=265 pending=35
admission latency (s): p50=13 p90=31 p99=40 max=40
admitted within 60s of submit start: 265 (4.4/s)
preempted workloads (current condition): 0 {}
jobs with pods placed: 265
jobs spanning >1 rack (위반): 1
pods per job distribution: 1pod=145, 2pod=72, 4pod=48
pending by topology: 9
```
