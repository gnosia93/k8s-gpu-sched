# Phase 0 / S0: 기본 kube-scheduler, 40 GPU Job 2개 동시 제출 (총 64 GPU)

| trial | job-a Running | job-b Running | job-a rendezvous 완료 | job-b rendezvous 완료 | 놀고 있는 GPU | 결과 |
|---|---|---|---|---|---|---|
| 1 | 5 | 3 | 5/5 | 0/5 | 24 | partial |
| 2 | 5 | 3 | 5/5 | 0/5 | 24 | partial |
| 3 | 3 | 5 | 0/5 | 5/5 | 24 | partial |
| 4 | 3 | 5 | 0/5 | 5/5 | 24 | partial |
| 5 | 5 | 3 | 5/5 | 0/5 | 24 | partial |

결과: deadlock 0회, partial 5회, clean 0회 (총 5회)
