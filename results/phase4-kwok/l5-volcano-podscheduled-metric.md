## L5. 같은 Workload 2000개를 volcano 로 제출 (L1과 같은 seed)

submit start 13:46:51
submit end 13:47:28 (37s), errors=0

### 제출 시작 60s 후
```
jobs=2000 bound=285 finished(Pod 삭제됨)=54 partially_bound(gang 깨짐)=12
job 생성→전체 Pod bind (s): p50=29 p90=53 p99=55
제출 시작 후 60s 안에 전체 bind된 Job: 285
Running Pod의 GPU 합계: 208 / 1536
```
### 제출 시작 180s 후
```
jobs=2000 bound=771 finished(Pod 삭제됨)=140 partially_bound(gang 깨짐)=5
job 생성→전체 Pod bind (s): p50=94 p90=149 p99=163
제출 시작 후 60s 안에 전체 bind된 Job: 215
Running Pod의 GPU 합계: 672 / 1536
```
### 제출 시작 600s 후
```
jobs=2000 bound=1685 finished(Pod 삭제됨)=277 partially_bound(gang 깨짐)=17
job 생성→전체 Pod bind (s): p50=177 p90=337 p99=451
제출 시작 후 60s 안에 전체 bind된 Job: 215
Running Pod의 GPU 합계: 0 / 1536
```
