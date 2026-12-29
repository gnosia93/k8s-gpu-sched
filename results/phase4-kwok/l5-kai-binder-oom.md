## L5. 같은 Workload 2000개를 kai 로 제출 (L1과 같은 seed)

submit start 13:33:05
submit end 13:33:26 (21s), errors=0

### 제출 시작 60s 후
```
jobs=2000 bound=248 finished(Pod 삭제됨)=0 partially_bound(gang 깨짐)=2
job 생성→전체 Pod bind (s): p50=26 p90=52 p99=58
제출 시작 후 60s 안에 전체 bind된 Job: 235
Running Pod의 GPU 합계: 360 / 1536
```
### 제출 시작 180s 후
```
jobs=2000 bound=367 finished(Pod 삭제됨)=20 partially_bound(gang 깨짐)=0
job 생성→전체 Pod bind (s): p50=43 p90=94 p99=105
제출 시작 후 60s 안에 전체 bind된 Job: 221
Running Pod의 GPU 합계: 0 / 1536
```
### 제출 시작 600s 후
```
jobs=2000 bound=388 finished(Pod 삭제됨)=20 partially_bound(gang 깨짐)=21
job 생성→전체 Pod bind (s): p50=46 p90=100 p99=293
제출 시작 후 60s 안에 전체 bind된 Job: 221
Running Pod의 GPU 합계: 0 / 1536
```
