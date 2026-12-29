## L5. 같은 Workload 2000개를 volcano 로 제출 (L1과 같은 seed)

submit start 14:35:22
submit end 14:36:01 (39s), errors=0

### 제출 시작 60s 후
```
jobs=2000 전체 bind=249 완료됐지만 Pod 기록 없음=51 일부 Pod만 bind(측정 시점)=16
job 생성→전체 Pod bind (s): p50=31 p90=49 p99=54
제출 시작 후 60s 안에 전체 bind된 Job: 247
Running Pod의 GPU 합계: 376 / 1536
```
### 제출 시작 180s 후
```
jobs=2000 전체 bind=779 완료됐지만 Pod 기록 없음=121 일부 Pod만 bind(측정 시점)=1
job 생성→전체 Pod bind (s): p50=93 p90=149 p99=165
제출 시작 후 60s 안에 전체 bind된 Job: 209
Running Pod의 GPU 합계: 0 / 1536
```
### 제출 시작 600s 후
```
jobs=2000 전체 bind=1696 완료됐지만 Pod 기록 없음=279 일부 Pod만 bind(측정 시점)=8
job 생성→전체 Pod bind (s): p50=180 p90=347 p99=428
제출 시작 후 60s 안에 전체 bind된 Job: 209
Running Pod의 GPU 합계: 0 / 1536
```
