## L5. 같은 Workload 2000개를 kueue 로 제출 (L1과 같은 seed)

submit start 14:07:45
submit end 14:08:09 (24s), errors=0

### 제출 시작 60s 후
```
jobs=2000 전체 bind=207 완료됐지만 Pod 기록 없음=0 일부 Pod만 bind(측정 시점)=10
job 생성→전체 Pod bind (s): p50=31 p90=54 p99=58
제출 시작 후 60s 안에 전체 bind된 Job: 196
Running Pod의 GPU 합계: 552 / 1536
```
### 제출 시작 180s 후
```
jobs=2000 전체 bind=699 완료됐지만 Pod 기록 없음=0 일부 Pod만 bind(측정 시점)=11
job 생성→전체 Pod bind (s): p50=104 p90=161 p99=172
제출 시작 후 60s 안에 전체 bind된 Job: 195
Running Pod의 GPU 합계: 368 / 1536
```
### 제출 시작 600s 후
```
jobs=2000 전체 bind=1986 완료됐지만 Pod 기록 없음=0 일부 Pod만 bind(측정 시점)=5
job 생성→전체 Pod bind (s): p50=226 p90=502 p99=577
제출 시작 후 60s 안에 전체 bind된 Job: 195
Running Pod의 GPU 합계: 472 / 1536
```
