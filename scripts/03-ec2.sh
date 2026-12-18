#!/usr/bin/env bash
# 03-ec2.sh - key pair + EC2 instance in the public subnet with the Learner Lab instance profile (R1, R3).
#
# Inputs:   INSTANCE_TYPE (optional, default t3.small: 2 vCPU / 2 GiB, enough to build the image and run Postgres)
# Uses:     latest Amazon Linux 2023 AMI (ec2 describe-images, owner amazon), LabInstanceProfile (LabRole),
#           IMDSv2 required with hop limit 2 so the app CONTAINER can reach the instance role credentials.
# Expected: instance running, PUBLIC_IP saved; bootstrap.sh has installed Docker (waits for it).

source "$(dirname "$0")/lib.sh"
check_aws
need PUBLIC_SUBNET_ID SG_ID

INSTANCE_TYPE="${INSTANCE_TYPE:-t3.small}"
KEY_NAME="${PROJECT}-key"

if [ ! -f "$KEY_FILE" ]; then
  log "Creating key pair $KEY_NAME -> $KEY_FILE (never commit this file)"
  mkdir -p "$(dirname "$KEY_FILE")"
  "$AWS" ec2 create-key-pair --key-name "$KEY_NAME" --key-type ed25519 \
    --query KeyMaterial --output text | tr -d '\r' > "$KEY_FILE"   # strip CRLF (Windows)
  chmod 600 "$KEY_FILE" 2>/dev/null || true
fi

if [ -z "${INSTANCE_ID:-}" ]; then
  # Newest Amazon Linux 2023 x86_64 image published by Amazon (SSM public parameters are blocked in Learner Lab)
  AMI_ID=$("$AWS" ec2 describe-images --owners amazon \
    --filters 'Name=name,Values=al2023-ami-2023.*-x86_64' 'Name=state,Values=available' \
    --query 'sort_by(Images,&CreationDate)[-1].ImageId' --output text)
  [[ "$AMI_ID" == ami-* ]] || die "no Amazon Linux 2023 AMI found"
  save AMI_ID "$AMI_ID"
  log "Launching $INSTANCE_TYPE from $AMI_ID"
  INSTANCE_ID=$("$AWS" ec2 run-instances --image-id "$AMI_ID" --instance-type "$INSTANCE_TYPE" \
    --key-name "$KEY_NAME" --subnet-id "$PUBLIC_SUBNET_ID" --security-group-ids "$SG_ID" \
    --iam-instance-profile Name=LabInstanceProfile \
    --metadata-options HttpTokens=required,HttpPutResponseHopLimit=2,HttpEndpoint=enabled \
    --block-device-mappings 'DeviceName=/dev/xvda,Ebs={VolumeSize=20,VolumeType=gp3,DeleteOnTermination=true}' \
    --user-data "file://$(native_path "$SCRIPTS_DIR/bootstrap.sh")" \
    --tag-specifications "$(tags instance ${PROJECT}-app)" \
    --query 'Instances[0].InstanceId' --output text)
  save INSTANCE_ID "$INSTANCE_ID"
  save INSTANCE_TYPE "$INSTANCE_TYPE"
fi

log "Waiting for $INSTANCE_ID to pass status checks (2-4 min)"
"$AWS" ec2 wait instance-running --instance-ids "$INSTANCE_ID"
PUBLIC_IP=$("$AWS" ec2 describe-instances --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
save PUBLIC_IP "$PUBLIC_IP"   # changes after every stop/start: re-run this script to refresh it
"$AWS" ec2 wait instance-status-ok --instance-ids "$INSTANCE_ID"

log "Waiting for bootstrap (Docker install) to finish"
for i in $(seq 1 40); do
  if ssh_ec2 'test -f /var/log/bootstrap.done' 2>/dev/null; then break; fi
  sleep 15
  [ "$i" -eq 40 ] && die "bootstrap did not finish; check /var/log/cloud-init-output.log on the instance"
done
ssh_ec2 'docker --version; docker compose version'

"$AWS" ec2 describe-instances --instance-ids "$INSTANCE_ID" --query \
  'Reservations[0].Instances[0].{Id:InstanceId,Type:InstanceType,AMI:ImageId,AZ:Placement.AvailabilityZone,PublicIp:PublicIpAddress,PrivateIp:PrivateIpAddress,Profile:IamInstanceProfile.Arn,State:State.Name}' \
  --output table
