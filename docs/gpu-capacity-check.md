# GPU instance 용량을 간접적으로 확인하는 방법

> [!IMPORTANT]
> AWS는 **On-Demand 용량이 AZ(Availability Zone)에 몇 대 남았는지 숫자로 알려 주지 않습니다.** 또 용량은 subnet이 아니라 **AZ 단위**로 정해집니다. 같은 AZ의 subnet은 모두 같은 용량을 나눠 씁니다.
> 아래 방법들은 "띄울 수 있을 가능성"을 간접적으로 보여 줄 뿐입니다. 확실하게 아는 방법은 실제로 띄워 보거나 Capacity Reservation을 만들어 보는 것뿐입니다(5번).

한 번에 1~4번을 조회하는 스크립트: [scripts/gpu-capacity-check.sh](../scripts/gpu-capacity-check.sh) (인스턴스를 띄우거나 예약하지 않으므로 과금 없음)

```bash
REGION=ap-northeast-2 TYPES="p4d.24xlarge p5.48xlarge p5en.48xlarge p6-b300.48xlarge" ./scripts/gpu-capacity-check.sh
```

## 요약

| # | 방법 | 알 수 있는 것 | 알 수 없는 것 | 과금 |
|---|---|---|---|---|
| 0 | AZ 이름 ↔ AZ ID 대응 | 계정마다 다른 AZ 이름(`ap-northeast-2a`)과 실제 위치(`apne2-az1`)의 대응 | | 없음 |
| 1 | [`describe-instance-type-offerings`](https://docs.aws.amazon.com/cli/latest/reference/ec2/describe-instance-type-offerings.html) | 그 AZ에서 그 instance type을 **파는지** | 남은 대수 | 없음 |
| 2 | [Service Quotas](https://docs.aws.amazon.com/servicequotas/latest/userguide/intro.html) | 내 계정이 **띄울 수 있는 한도**(vCPU) | AWS 쪽 재고 | 없음 |
| 3 | [Spot placement score](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/spot-placement-score.html) | **Spot** 용량을 받을 가능성(1~10점) | On-Demand 재고, 정확한 대수 | 없음 |
| 4 | [Capacity Blocks for ML](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-capacity-blocks.html) 제공량 조회 | 미리 살 수 있는 GPU 블록의 날짜, 대수, 가격(이번 조회에서는 7일 앞까지) | 당장의 On-Demand 재고 | 조회는 없음, 구매하면 선결제 |
| 5 | [On-Demand Capacity Reservation](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-capacity-reservations.html) 만들어 보기 | **지금 확보 가능한지 확실하게** | | 만들면 바로 과금(쓰지 않아도) |
| 6 | Auto Scaling 활동 기록 | 실제로 띄우려다 실패한 이유 | | 띄우기에 성공하면 과금 |

## 0. AZ 이름과 AZ ID

`ap-northeast-2a` 같은 AZ 이름은 계정마다 실제 위치가 다르게 대응될 수 있습니다. Spot placement score는 AZ ID(`apne2-az1`)로 답하므로 먼저 대응을 봅니다.

```bash
aws ec2 describe-availability-zones --region ap-northeast-2 \
  --query 'AvailabilityZones[].[ZoneName,ZoneId]' --output text
```

```
ap-northeast-2a	apne2-az1
ap-northeast-2b	apne2-az2
ap-northeast-2c	apne2-az3
ap-northeast-2d	apne2-az4
```

## 1. 어느 AZ에서 파는가

```bash
aws ec2 describe-instance-type-offerings --region ap-northeast-2 --location-type availability-zone \
  --filters Name=instance-type,Values=p4d.24xlarge,p5.48xlarge,p5en.48xlarge,p6-b300.48xlarge \
  --query 'InstanceTypeOfferings[].[InstanceType,Location]' --output text | sort
```

```
p4d.24xlarge	ap-northeast-2b
p4d.24xlarge	ap-northeast-2d
p5.48xlarge	ap-northeast-2a
p5en.48xlarge	ap-northeast-2a
p6-b300.48xlarge	ap-northeast-2c
```

- 여기에 없는 AZ에서는 아예 띄울 수 없습니다. 클러스터 VPC에 그 AZ의 subnet이 없으면 subnet부터 만들어야 합니다. 이 저장소에서는 p6-b300 때문에 2c subnet을 추가했습니다([infra/nodegroup-gpu-p6.yaml](../infra/nodegroup-gpu-p6.yaml)).
- 같은 방법으로 VPC endpoint 서비스가 지원하는 AZ도 확인할 수 있습니다. ECR interface endpoint는 서울에서 2a/2b/2c만 지원합니다.

```bash
aws ec2 describe-vpc-endpoint-services --region ap-northeast-2 \
  --service-names com.amazonaws.ap-northeast-2.ecr.dkr --query 'ServiceDetails[0].AvailabilityZones' --output text
```

## 2. 내 계정의 한도 (Service Quotas)

GPU instance 한도는 대수가 아니라 **vCPU 합계**입니다(p4d/p5/p6 = 96~192 vCPU/대).

```bash
# Running On-Demand P instances
aws service-quotas get-service-quota --region ap-northeast-2 --service-code ec2 --quota-code L-417A185B \
  --query 'Quota.[QuotaName,Value]' --output text
# All P Spot Instance Requests
aws service-quotas get-service-quota --region ap-northeast-2 --service-code ec2 --quota-code L-7212CCBC \
  --query 'Quota.[QuotaName,Value]' --output text
```

```
Running On-Demand P instances	768.0
All P Spot Instance Requests	768.0
```

- 한도가 남아 있어도 AWS 쪽 재고가 없으면 `InsufficientInstanceCapacity`가 납니다. 반대로 재고가 있어도 한도를 넘으면 `VcpuLimitExceeded`가 납니다.
- 한도를 늘리는 요청은 바로 처리되지 않을 수 있습니다. 이 저장소에서 Standard instance 한도 증가를 요청했을 때는 승인 없이 `CASE_CLOSED`가 됐습니다.

## 3. Spot placement score

Spot 용량을 받을 가능성을 1~10점으로 알려 줍니다. On-Demand 재고와 같지는 않지만, **점수가 1이면 그 AZ에 여유가 거의 없다**는 신호로 볼 수 있습니다.

```bash
for t in p4d.24xlarge p5.48xlarge p5en.48xlarge p6-b300.48xlarge; do
  echo "$t: $(aws ec2 get-spot-placement-scores --region ap-northeast-2 --instance-types $t \
    --target-capacity 1 --single-availability-zone --region-names ap-northeast-2 \
    --query 'SpotPlacementScores[].[AvailabilityZoneId,Score]' --output text | tr '\t\n' '= ')"
done
```

```
p4d.24xlarge: apne2-az4=1 apne2-az2=1
p5.48xlarge: apne2-az1=9
p5en.48xlarge: apne2-az1=7
p6-b300.48xlarge: apne2-az3=9
```

- `--target-capacity`를 실제로 필요한 대수(예: 16)로 바꾸면 그 규모의 가능성을 봅니다.
- `--single-availability-zone`을 빼면 Region 전체 점수를 줍니다. 분산 학습처럼 한 AZ에 모여야 하면 넣습니다.

## 4. Capacity Blocks for ML 제공량

GPU instance를 날짜와 기간을 정해 미리 사는 상품입니다. 조회는 무료이고, 살 수 있는 블록의 시작 시각·대수·선결제 금액을 보여 줍니다.

```bash
aws ec2 describe-capacity-block-offerings --region ap-northeast-2 \
  --instance-type p5en.48xlarge --instance-count 1 --capacity-duration-hours 24 \
  --start-date-range "$(date -u -d '+1 hour' +%FT%TZ)" --end-date-range "$(date -u -d '+7 day' +%FT%TZ)" \
  --query 'CapacityBlockOfferings[:3].[AvailabilityZone,StartDate,InstanceCount,UpfrontFee,CurrencyCode]' --output text
```

2026-12-29 16:37 UTC 조회 결과 (1대, 24시간):

| instance type | 결과 |
|---|---|
| p5en.48xlarge | ap-northeast-2a, 2026-12-30 11:30 UTC 시작, **$1,515.79** |
| p6-b300.48xlarge | ap-northeast-2c, 2026-12-30 11:30 UTC 시작, **$3,100.03** |
| p4d, p4de, p5, p5e, p6-b200 | 서울에서 Capacity Block 미지원 |

- 조회 범위(`--end-date-range`)가 너무 멀면 `End date must not be later than ...` 오류가 납니다. 이번 조회에서는 7일이 한계였습니다.
- 구매는 `aws ec2 purchase-capacity-block`입니다. **선결제이고 취소할 수 없으니** 조회와 구분해서 씁니다.

## 5. On-Demand Capacity Reservation 만들어 보기 (확실하지만 과금)

지금 바로 확보할 수 있는지 확실히 알 수 있습니다. 만들어지면 **인스턴스를 띄우지 않아도 On-Demand 요금이 나가므로** 확인 후 바로 취소합니다.

```bash
# 만들기: 성공하면 State=active, 용량이 없으면 InsufficientInstanceCapacity 오류
CR=$(aws ec2 create-capacity-reservation --region ap-northeast-2 \
  --instance-type p5.48xlarge --instance-platform Linux/UNIX --availability-zone ap-northeast-2a \
  --instance-count 1 --end-date-type unlimited --query 'CapacityReservation.CapacityReservationId' --output text)
aws ec2 describe-capacity-reservations --region ap-northeast-2 --capacity-reservation-ids "$CR" \
  --query 'CapacityReservations[0].[State,AvailableInstanceCount]' --output text
# 바로 취소
aws ec2 cancel-capacity-reservation --region ap-northeast-2 --capacity-reservation-id "$CR"
```

> [!WARNING]
> 이 저장소에서는 5번을 실행하지 않았습니다. 대신 6번(실제로 node group을 1대로 늘려 보기)으로 확인했습니다.

## 6. 실제로 띄워 보고 실패 이유 보기 (Auto Scaling 활동 기록)

EKS managed node group을 1대로 늘리면 Auto Scaling group이 띄우기를 시도하고, 실패하면 이유를 남깁니다. 용량이 생길 때까지 **계속 재시도**하므로, 원하지 않을 때 뜨지 않도록 확인이 끝나면 0대로 되돌립니다.

```bash
NG=mig-h100
aws eks update-nodegroup-config --cluster-name k8s-gpu-sched --region ap-northeast-2 --nodegroup-name $NG \
  --scaling-config minSize=0,maxSize=1,desiredSize=1
ASG=$(aws eks describe-nodegroup --cluster-name k8s-gpu-sched --region ap-northeast-2 --nodegroup-name $NG \
  --query 'nodegroup.resources.autoScalingGroups[0].name' --output text)
aws autoscaling describe-scaling-activities --region ap-northeast-2 --auto-scaling-group-name "$ASG" --max-items 3 \
  --query 'Activities[].[StartTime,StatusCode,StatusMessage]' --output text
```

2026-12-29에 이 저장소에서 시도한 결과 (On-Demand, 1대):

| instance type | AZ | 결과 |
|---|---|---|
| p4d.24xlarge | 2d | `InsufficientInstanceCapacity` (12:44, 16:30 UTC) |
| p4d.24xlarge | 2b | `InsufficientInstanceCapacity` (16:34 UTC) |
| p5.48xlarge | 2a | `InsufficientInstanceCapacity` (16:34 UTC) |
| p5en.48xlarge | 2a | `InsufficientInstanceCapacity` (16:34 UTC) |
| p6-b300.48xlarge | 2c | `InsufficientInstanceCapacity` (16:37 UTC) |

Spot placement score가 1이었던 p4d는 On-Demand도 없었습니다. 반대로 Spot 점수 9였던 p5, p6-b300도 On-Demand는 없었습니다. **Spot 점수가 높다고 On-Demand가 있는 것은 아닙니다.**

## GPU를 확보하는 순서 (권장)

1. **1번**으로 instance type을 파는 AZ를 찾고, 클러스터에 그 AZ의 subnet이 있는지 봅니다.
2. **2번**으로 한도(vCPU)를 확인합니다. 모자라면 미리 증가를 요청합니다.
3. **3번** Spot 점수로 AZ별 여유를 가늠합니다.
4. On-Demand로 시도합니다(6번). 실패하면:
   - 짧은 테스트라면 **Spot**으로 시도합니다(중단될 수 있음).
   - 날짜를 정해 확실히 써야 하면 **4번 Capacity Block**을 삽니다.
   - 장기간 계속 써야 하면 **On-Demand Capacity Reservation**이나 [Savings Plans](https://aws.amazon.com/savingsplans/)와 함께 AWS 계정 팀에 용량을 요청합니다.
