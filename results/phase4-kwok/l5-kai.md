## L5. 같은 Workload 2000개를 kai 로 제출 (L1과 같은 seed)

submit start 14:21:21
submit end 14:21:41 (20s), errors=0

### 제출 시작 60s 후
```
jobs=2000 전체 bind=194 완료됐지만 Pod 기록 없음=4 일부 Pod만 bind(측정 시점)=8
job 생성→전체 Pod bind (s): p50=30 p90=52 p99=58
제출 시작 후 60s 안에 전체 bind된 Job: 191
Running Pod의 GPU 합계: 376 / 1536
```
### 제출 시작 180s 후
```
jobs=2000 전체 bind=494 완료됐지만 Pod 기록 없음=23 일부 Pod만 bind(측정 시점)=13
job 생성→전체 Pod bind (s): p50=84 p90=158 p99=173
제출 시작 후 60s 안에 전체 bind된 Job: 167
Running Pod의 GPU 합계: 536 / 1536
```
### 제출 시작 600s 후
```
jobs=2000 전체 bind=1858 완료됐지만 Pod 기록 없음=58 일부 Pod만 bind(측정 시점)=7
job 생성→전체 Pod bind (s): p50=322 p90=531 p99=571
제출 시작 후 60s 안에 전체 bind된 Job: 167
Running Pod의 GPU 합계: 8 / 1536
```
