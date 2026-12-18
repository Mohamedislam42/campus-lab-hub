#!/usr/bin/env bash
# 06-checks.sh - reusable operational status report (R7, R8, T7).
#
# AWS CLI operations across three services (EC2, EBS, S3) plus CloudWatch when the lab allows it,
# then Docker status/health/logs from the instance. Read-only: changes nothing.
# Output:   printed and saved to evidence/checks-<UTC timestamp>.log
# Expected: instance running with 2/2 status checks ok, data volume in-use, bucket versioning Enabled,
#           both containers "healthy", /health returns {"status":"ok",...}.

source "$(dirname "$0")/lib.sh"
check_aws
need INSTANCE_ID DATA_VOLUME_ID S3_BUCKET PUBLIC_IP

OUT="$EVIDENCE_DIR/checks-$(date -u +%Y%m%dT%H%M%SZ).log"
{
  echo "# Status report $(date -u '+%Y-%m-%d %H:%M:%S UTC')"

  log "[EC2] instance and status checks"
  "$AWS" ec2 describe-instances --instance-ids "$INSTANCE_ID" --query \
    'Reservations[0].Instances[0].{Id:InstanceId,State:State.Name,Type:InstanceType,AZ:Placement.AvailabilityZone,PublicIp:PublicIpAddress}' --output table
  "$AWS" ec2 describe-instance-status --instance-ids "$INSTANCE_ID" --query \
    'InstanceStatuses[0].{System:SystemStatus.Status,Instance:InstanceStatus.Status}' --output table

  log "[EBS] volumes attached to the instance, and project snapshots"
  "$AWS" ec2 describe-volumes --filters "Name=attachment.instance-id,Values=$INSTANCE_ID" --query \
    'Volumes[].{Id:VolumeId,Size:Size,Type:VolumeType,State:State,Device:Attachments[0].Device,AZ:AvailabilityZone}' --output table
  "$AWS" ec2 describe-snapshots --owner-ids self --filters "Name=tag:Project,Values=$PROJECT" --query \
    'Snapshots[].{Id:SnapshotId,Volume:VolumeId,State:State,Started:StartTime}' --output table

  log "[S3] bucket protection and object versions"
  "$AWS" s3api get-bucket-versioning --bucket "$S3_BUCKET" --output text
  "$AWS" s3api get-public-access-block --bucket "$S3_BUCKET" --output text
  "$AWS" s3api list-object-versions --bucket "$S3_BUCKET" --query \
    'Versions[].{Key:Key,Version:VersionId,Latest:IsLatest,Size:Size,Modified:LastModified}' --output table

  log "[CloudWatch] average CPU, last hour (may be denied in Learner Lab)"
  "$AWS" cloudwatch get-metric-statistics --namespace AWS/EC2 --metric-name CPUUtilization \
    --dimensions "Name=InstanceId,Value=$INSTANCE_ID" --statistics Average --period 300 \
    --start-time "$(date -u -d '-1 hour' +%Y-%m-%dT%H:%M:%SZ)" --end-time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --query 'sort_by(Datapoints,&Timestamp)[].[Timestamp,Average]' --output text \
    || echo "CloudWatch not available - using docker stats below instead"

  log "[Docker] containers, health, resource use, recent logs"
  ssh_ec2 'cd /opt/campus-lab-hub && docker compose ps &&
           docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}" &&
           echo && docker compose logs --tail 10 app && df -hT /data && docker compose exec -T app curl -fsS http://localhost:8000/health; echo'

  log "[Public] health endpoint from outside"
  curl -sS -w '  [HTTP %{http_code}]\n' "https://${PUBLIC_HOST:-$PUBLIC_IP}/health"
} 2>&1 | tee "$OUT"
echo "saved: $OUT"
