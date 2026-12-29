#!/usr/bin/env bash
# I1 비교용: 노드가 NAT gateway를 거치지 않고 private ECR에서 이미지를 받도록 VPC endpoint를 만든다/지운다.
#   - interface endpoint: com.amazonaws.<region>.ecr.api, ecr.dkr (private subnet마다, private DNS 켬)
#   - gateway endpoint:   com.amazonaws.<region>.s3 (ECR layer는 S3에서 내려받으므로 필요. private route table에 붙임)
# public ECR(public.ecr.aws)용 VPC endpoint는 없다. 그래서 이미지를 먼저 private ECR로 복사해 둔다.
#
# 사용법: infra/vpc-endpoints-ecr.sh create|delete|status
set -euo pipefail
R=${REGION:-ap-northeast-2}
CLUSTER=${CLUSTER:-k8s-gpu-sched}
TAG=i1-ecr-endpoint
VPC=$(aws eks describe-cluster --name "$CLUSTER" --region "$R" --query cluster.resourcesVpcConfig.vpcId --output text)
CIDR=$(aws ec2 describe-vpcs --vpc-ids "$VPC" --region "$R" --query 'Vpcs[0].CidrBlock' --output text)
# NAT gateway로 나가는 route table = private subnet의 route table
mapfile -t RTBS < <(aws ec2 describe-route-tables --region "$R" --filters Name=vpc-id,Values="$VPC" \
  --query 'RouteTables[?Routes[?NatGatewayId!=null]].RouteTableId' --output text | tr '\t' '\n')
mapfile -t SUBNETS < <(aws ec2 describe-route-tables --region "$R" --route-table-ids "${RTBS[@]}" \
  --query 'RouteTables[].Associations[].SubnetId' --output text | tr '\t' '\n')

ids() { aws ec2 describe-vpc-endpoints --region "$R" --filters Name=vpc-id,Values="$VPC" Name=tag:purpose,Values="$TAG" \
  --query 'VpcEndpoints[?State!=`deleted`].VpcEndpointId' --output text; }

create() {
  local sg; sg=$(aws ec2 describe-security-groups --region "$R" --filters Name=vpc-id,Values="$VPC" Name=group-name,Values="$TAG" \
    --query 'SecurityGroups[0].GroupId' --output text)
  if [[ "$sg" == "None" ]]; then
    sg=$(aws ec2 create-security-group --region "$R" --vpc-id "$VPC" --group-name "$TAG" \
      --description "HTTPS from VPC to ECR interface endpoints" --query GroupId --output text)
    aws ec2 authorize-security-group-ingress --region "$R" --group-id "$sg" --protocol tcp --port 443 --cidr "$CIDR" >/dev/null
  fi
  for svc in ecr.api ecr.dkr; do
    # ECR interface endpoint는 ap-northeast-2에서 2a/2b/2c만 지원한다(2d 없음). 지원 AZ의 subnet에만 만든다.
    # 다른 AZ의 노드는 private DNS로 이 ENI에 AZ를 건너 접근한다. layer는 S3 gateway endpoint(route table 기반, AZ 제약 없음)로 받는다.
    local azs; azs=$(aws ec2 describe-vpc-endpoint-services --region "$R" --service-names "com.amazonaws.$R.$svc" \
      --query 'ServiceDetails[0].AvailabilityZones' --output text)
    local subs=()
    for sn in "${SUBNETS[@]}"; do
      local z; z=$(aws ec2 describe-subnets --region "$R" --subnet-ids "$sn" --query 'Subnets[0].AvailabilityZone' --output text)
      [[ " $azs " == *"$z"* ]] && subs+=("$sn") || echo "skip $svc in $z (not supported)" >&2
    done
    aws ec2 create-vpc-endpoint --region "$R" --vpc-id "$VPC" --vpc-endpoint-type Interface \
      --service-name "com.amazonaws.$R.$svc" --subnet-ids "${subs[@]}" --security-group-ids "$sg" \
      --private-dns-enabled --tag-specifications "ResourceType=vpc-endpoint,Tags=[{Key=purpose,Value=$TAG},{Key=Name,Value=$TAG-$svc}]" \
      --query VpcEndpoint.VpcEndpointId --output text
  done
  aws ec2 create-vpc-endpoint --region "$R" --vpc-id "$VPC" --vpc-endpoint-type Gateway \
    --service-name "com.amazonaws.$R.s3" --route-table-ids "${RTBS[@]}" \
    --tag-specifications "ResourceType=vpc-endpoint,Tags=[{Key=purpose,Value=$TAG},{Key=Name,Value=$TAG-s3}]" \
    --query VpcEndpoint.VpcEndpointId --output text
  echo "waiting for endpoints to become available"
  for _ in $(seq 1 60); do
    local pend; pend=$(aws ec2 describe-vpc-endpoints --region "$R" --vpc-endpoint-ids $(ids) \
      --query 'length(VpcEndpoints[?State!=`available`])' --output text)
    [[ "$pend" == "0" ]] && break; sleep 10
  done
  status
}

delete() {
  local e; e=$(ids)
  [[ -n "$e" ]] && aws ec2 delete-vpc-endpoints --region "$R" --vpc-endpoint-ids $e >/dev/null
  for _ in $(seq 1 60); do [[ -z "$(ids)" ]] && break; sleep 10; done
  local sg; sg=$(aws ec2 describe-security-groups --region "$R" --filters Name=vpc-id,Values="$VPC" Name=group-name,Values="$TAG" \
    --query 'SecurityGroups[0].GroupId' --output text)
  [[ "$sg" != "None" ]] && aws ec2 delete-security-group --region "$R" --group-id "$sg"
  status
}

status() {
  aws ec2 describe-vpc-endpoints --region "$R" --filters Name=vpc-id,Values="$VPC" Name=tag:purpose,Values="$TAG" \
    --query 'VpcEndpoints[].[VpcEndpointId,ServiceName,VpcEndpointType,State]' --output text
}

"${1:-status}"
