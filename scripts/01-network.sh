#!/usr/bin/env bash
# 01-network.sh - custom VPC with a public and a private subnet (R2).
#
# Creates:  VPC 10.0.0.0/16
#           public subnet  10.0.1.0/24  (route 0.0.0.0/0 -> Internet Gateway, hosts the EC2 instance)
#           private subnet 10.0.2.0/24  (route table has ONLY the local route; no IGW, no NAT)
#           security group: 80/tcp from anywhere, 22/tcp only from ADMIN_CIDR. No database port.
# Inputs:   ADMIN_CIDR (optional) - defaults to this machine's public IP /32
#           AZ (optional)         - defaults to us-east-1a
# Expected: IDs saved to state.env; re-running skips anything already created.

source "$(dirname "$0")/lib.sh"
check_aws

AZ="${AZ:-${AWS_DEFAULT_REGION}a}"
ADMIN_CIDR="${ADMIN_CIDR:-$(curl -fsS https://checkip.amazonaws.com | tr -d '[:space:]')/32}"
[[ "$ADMIN_CIDR" =~ ^[0-9.]+/[0-9]+$ ]] || die "could not determine ADMIN_CIDR (got '$ADMIN_CIDR')"
save AZ "$AZ"
save ADMIN_CIDR "$ADMIN_CIDR"

if [ -z "${VPC_ID:-}" ]; then
  log "Creating VPC 10.0.0.0/16"
  VPC_ID=$("$AWS" ec2 create-vpc --cidr-block 10.0.0.0/16 \
    --tag-specifications "$(tags vpc ${PROJECT}-vpc)" --query Vpc.VpcId --output text)
  "$AWS" ec2 wait vpc-available --vpc-ids "$VPC_ID"
  "$AWS" ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-hostnames
  save VPC_ID "$VPC_ID"
fi

if [ -z "${IGW_ID:-}" ]; then
  log "Creating and attaching Internet Gateway"
  IGW_ID=$("$AWS" ec2 create-internet-gateway \
    --tag-specifications "$(tags internet-gateway ${PROJECT}-igw)" \
    --query InternetGateway.InternetGatewayId --output text)
  "$AWS" ec2 attach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID"
  save IGW_ID "$IGW_ID"
fi

if [ -z "${PUBLIC_SUBNET_ID:-}" ]; then
  log "Creating public subnet 10.0.1.0/24 in $AZ"
  PUBLIC_SUBNET_ID=$("$AWS" ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block 10.0.1.0/24 \
    --availability-zone "$AZ" --tag-specifications "$(tags subnet ${PROJECT}-public)" \
    --query Subnet.SubnetId --output text)
  "$AWS" ec2 modify-subnet-attribute --subnet-id "$PUBLIC_SUBNET_ID" --map-public-ip-on-launch
  save PUBLIC_SUBNET_ID "$PUBLIC_SUBNET_ID"
fi

if [ -z "${PRIVATE_SUBNET_ID:-}" ]; then
  log "Creating private subnet 10.0.2.0/24 in $AZ"
  PRIVATE_SUBNET_ID=$("$AWS" ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block 10.0.2.0/24 \
    --availability-zone "$AZ" --tag-specifications "$(tags subnet ${PROJECT}-private)" \
    --query Subnet.SubnetId --output text)
  save PRIVATE_SUBNET_ID "$PRIVATE_SUBNET_ID"
fi

if [ -z "${PUBLIC_RT_ID:-}" ]; then
  log "Public route table: 0.0.0.0/0 -> IGW"
  PUBLIC_RT_ID=$("$AWS" ec2 create-route-table --vpc-id "$VPC_ID" \
    --tag-specifications "$(tags route-table ${PROJECT}-public-rt)" --query RouteTable.RouteTableId --output text)
  "$AWS" ec2 create-route --route-table-id "$PUBLIC_RT_ID" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW_ID" >/dev/null
  "$AWS" ec2 associate-route-table --route-table-id "$PUBLIC_RT_ID" --subnet-id "$PUBLIC_SUBNET_ID" >/dev/null
  save PUBLIC_RT_ID "$PUBLIC_RT_ID"
fi

if [ -z "${PRIVATE_RT_ID:-}" ]; then
  log "Private route table: local route only (no Internet Gateway, no NAT)"
  PRIVATE_RT_ID=$("$AWS" ec2 create-route-table --vpc-id "$VPC_ID" \
    --tag-specifications "$(tags route-table ${PROJECT}-private-rt)" --query RouteTable.RouteTableId --output text)
  "$AWS" ec2 associate-route-table --route-table-id "$PRIVATE_RT_ID" --subnet-id "$PRIVATE_SUBNET_ID" >/dev/null
  save PRIVATE_RT_ID "$PRIVATE_RT_ID"
fi

if [ -z "${SG_ID:-}" ]; then
  log "Security group: HTTP 80 from anywhere, SSH 22 only from $ADMIN_CIDR"
  SG_ID=$("$AWS" ec2 create-security-group --group-name "${PROJECT}-app-sg" \
    --description "Campus Lab Hub app: HTTP public, SSH admin only, no DB port" --vpc-id "$VPC_ID" \
    --tag-specifications "$(tags security-group ${PROJECT}-app-sg)" --query GroupId --output text)
  "$AWS" ec2 authorize-security-group-ingress --group-id "$SG_ID" --ip-permissions \
    "IpProtocol=tcp,FromPort=80,ToPort=80,IpRanges=[{CidrIp=0.0.0.0/0,Description=HTTP app}]" \
    "IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges=[{CidrIp=$ADMIN_CIDR,Description=SSH admin only}]" >/dev/null
  save SG_ID "$SG_ID"
fi

log "Network ready"
"$AWS" ec2 describe-route-tables --filters "Name=vpc-id,Values=$VPC_ID" \
  --query 'RouteTables[].{Table:Tags[?Key==`Name`]|[0].Value,Routes:Routes[].[DestinationCidrBlock,GatewayId]}' --output json
