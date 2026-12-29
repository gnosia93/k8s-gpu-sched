#!/usr/bin/env bash
# GPU instance 용량을 간접적으로 확인한다 (docs/gpu-capacity-check.md)
#   1) 어느 AZ에서 파는가 (describe-instance-type-offerings)
#   2) Service Quotas (On-Demand / Spot P instance vCPU)
#   3) Spot placement score (1~10)
#   4) EC2 Capacity Blocks for ML 제공량과 가격 (최대 7일 앞까지)
# 실제 인스턴스를 띄우거나 예약하지 않는다(과금 없음).
#
# 사용법: REGION=ap-northeast-2 TYPES="p4d.24xlarge p5.48xlarge" scripts/gpu-capacity-check.sh
set -uo pipefail
R=${REGION:-ap-northeast-2}
TYPES=${TYPES:-p4d.24xlarge p4de.24xlarge p5.48xlarge p5e.48xlarge p5en.48xlarge p6-b200.48xlarge p6-b300.48xlarge}
CB_HOURS=${CB_HOURS:-24}

echo "## GPU 용량 간접 확인 ($R, $(date -u +%FT%TZ))"
echo
echo "### AZ 이름과 AZ ID (계정마다 이름-ID 대응이 다르다)"
echo '```'
aws ec2 describe-availability-zones --region "$R" --query 'AvailabilityZones[].[ZoneName,ZoneId]' --output text
echo '```'
echo
echo "### 1. 제공 AZ"
echo '```'
# shellcheck disable=SC2086
aws ec2 describe-instance-type-offerings --region "$R" --location-type availability-zone \
  --filters Name=instance-type,Values="$(echo $TYPES | tr ' ' ',')" \
  --query 'InstanceTypeOfferings[].[InstanceType,Location]' --output text | sort
echo '```'
echo
echo "### 2. Service Quotas (vCPU 기준)"
echo '```'
for q in L-417A185B L-7212CCBC; do
  aws service-quotas get-service-quota --region "$R" --service-code ec2 --quota-code "$q" \
    --query 'Quota.[QuotaName,Value]' --output text
done
echo '```'
echo
echo "### 3. Spot placement score (1~10, 1대, AZ 하나에 몰아서)"
echo '```'
for t in $TYPES; do
  s=$(aws ec2 get-spot-placement-scores --region "$R" --instance-types "$t" --target-capacity 1 \
      --single-availability-zone --region-names "$R" \
      --query 'SpotPlacementScores[].[AvailabilityZoneId,Score]' --output text 2>&1 | tr '\t\n' '= ' )
  echo "$t: ${s:-점수 없음(제공하지 않음)}"
done
echo '```'
echo
echo "### 4. Capacity Blocks for ML 제공량 (1대, ${CB_HOURS}시간, 지금부터 7일 안)"
echo '```'
S=$(date -u -d '+1 hour' +%FT%TZ); E=$(date -u -d '+7 day' +%FT%TZ)
for t in $TYPES; do
  out=$(aws ec2 describe-capacity-block-offerings --region "$R" --instance-type "$t" --instance-count 1 \
        --capacity-duration-hours "$CB_HOURS" --start-date-range "$S" --end-date-range "$E" \
        --query 'CapacityBlockOfferings[:3].[AvailabilityZone,StartDate,InstanceCount,UpfrontFee,CurrencyCode]' --output text 2>&1)
  if [[ "$out" == *"not supported"* ]]; then out="이 Region에서 Capacity Block 미지원"; fi
  [[ -z "$out" ]] && out="제공 없음"
  echo "$t:"; echo "$out" | sed 's/^/  /'
done
echo '```'
