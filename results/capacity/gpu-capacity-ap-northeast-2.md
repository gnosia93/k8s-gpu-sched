## GPU 용량 간접 확인 (ap-northeast-2, 2026-12-29T16:37:46Z)

### AZ 이름과 AZ ID (계정마다 이름-ID 대응이 다르다)
```
ap-northeast-2a	apne2-az1
ap-northeast-2b	apne2-az2
ap-northeast-2c	apne2-az3
ap-northeast-2d	apne2-az4
```

### 1. 제공 AZ
```
p4d.24xlarge	ap-northeast-2b
p4d.24xlarge	ap-northeast-2d
p5.48xlarge	ap-northeast-2a
p5en.48xlarge	ap-northeast-2a
p6-b300.48xlarge	ap-northeast-2c
```

### 2. Service Quotas (vCPU 기준)
```
Running On-Demand P instances	768.0
All P Spot Instance Requests	768.0
```

### 3. Spot placement score (1~10, 1대, AZ 하나에 몰아서)
```
p4d.24xlarge: apne2-az4=1 apne2-az2=1 
p4de.24xlarge: 점수 없음(제공하지 않음)
p5.48xlarge: apne2-az1=9 
p5e.48xlarge: 점수 없음(제공하지 않음)
p5en.48xlarge: apne2-az1=7 
p6-b200.48xlarge: 점수 없음(제공하지 않음)
p6-b300.48xlarge: apne2-az3=9 
```

### 4. Capacity Blocks for ML 제공량 (1대, 24시간, 지금부터 7일 안)
```
p4d.24xlarge:
  이 Region에서 Capacity Block 미지원
p4de.24xlarge:
  이 Region에서 Capacity Block 미지원
p5.48xlarge:
  이 Region에서 Capacity Block 미지원
p5e.48xlarge:
  이 Region에서 Capacity Block 미지원
p5en.48xlarge:
  ap-northeast-2a	2026-12-30T11:30:00+00:00	1	1515.7900	USD
p6-b200.48xlarge:
  이 Region에서 Capacity Block 미지원
p6-b300.48xlarge:
  ap-northeast-2c	2026-12-30T11:30:00+00:00	1	3100.0300	USD
```
