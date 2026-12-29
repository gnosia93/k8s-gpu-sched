## L5. 같은 Workload 2000개를 kueue 로 제출 (L1과 같은 seed)

submit start 13:19:31
submit end 13:19:54 (23s), errors=0

### 제출 시작 60s 후
```
jobs=2000 bound=233 finished(Pod 삭제됨)=0 partially_bound(gang 깨짐)=2
job 생성→전체 Pod bind (s): p50=35 p90=52 p99=58
제출 시작 후 60s 안에 전체 bind된 Job: 229
Running Pod의 GPU 합계: 536 / 1536
```
### 제출 시작 180s 후
```
jobs=2000 bound=729 finished(Pod 삭제됨)=0 partially_bound(gang 깨짐)=6
job 생성→전체 Pod bind (s): p50=100 p90=159 p99=173
제출 시작 후 60s 안에 전체 bind된 Job: 221
Running Pod의 GPU 합계: 336 / 1536
```
### 제출 시작 600s 후
```
jobs=2000 bound=2000 finished(Pod 삭제됨)=0 partially_bound(gang 깨짐)=0
job 생성→전체 Pod bind (s): p50=220 p90=488 p99=570
제출 시작 후 60s 안에 전체 bind된 Job: 221
Running Pod의 GPU 합계: 176 / 1536
```
