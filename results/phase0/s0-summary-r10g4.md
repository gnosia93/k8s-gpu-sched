# Phase 0 / S0: 기본 kube-scheduler, Job 2개(Pod 10 x GPU 4) 동시 제출 (총 64 GPU)

| trial | job-a Running | job-b Running | job-a rendezvous 완료 | job-b rendezvous 완료 | 놀고 있는 GPU | 결과 |
|---|---|---|---|---|---|---|
| 1 | 10 | 6 | 10/10 | 0/10 | 24 | partial |
| 2 | 6 | 10 | 0/10 | 10/10 | 24 | partial |
| 3 | 6 | 10 | 0/10 | 10/10 | 24 | partial |
| 4 | 9 | 7 | 0/10 | 0/10 | 64 | deadlock |
| 5 | 9 | 7 | 0/10 | 0/10 | 64 | deadlock |

결과: deadlock 2회, partial 3회, clean 0회 (총 5회)
