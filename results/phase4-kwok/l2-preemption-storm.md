## L2. 선점 폭주: low 400개로 채운 뒤 high 150개 제출

```
kwok-a100: used=224 borrowed=128
kwok-h100: used=792 borrowed=88
```
high submit 13:12:58
### high 제출 30s 후
```
high admitted: 137 / 150
low preempted (Preempted=True 이력): 124
low admitted: 386
kwok-a100: used=392 borrowed=168
kwok-h100: used=928 borrowed=136
```
### high 제출 90s 후
```
high admitted: 150 / 150
low preempted (Preempted=True 이력): 124
low admitted: 400
kwok-a100: used=0 borrowed=0
kwok-h100: used=0 borrowed=0
```
### high 제출 180s 후
```
high admitted: 150 / 150
low preempted (Preempted=True 이력): 124
low admitted: 400
kwok-a100: used=0 borrowed=0
kwok-h100: used=0 borrowed=0
```
