#!/usr/bin/env bash
# 99-cleanup.sh - delete every resource the other scripts created, in dependency order (R8).
#
# DESTRUCTIVE. Runs only with CONFIRM=yes:   CONFIRM=yes bash scripts/99-cleanup.sh
# Order:    instance -> Elastic IP -> volumes -> snapshots -> bucket (all versions) -> key pair -> SG -> route tables
#           -> subnets -> IGW -> VPC.  Each step is skipped if its ID is missing, and errors in one
#           step do not stop the rest. Finishes with a check that nothing tagged Project=campus-lab-hub remains.

source "$(dirname "$0")/lib.sh"
set +e   # keep going: a partial cleanup is better than stopping half way
[ "${CONFIRM:-}" = "yes" ] || die "this deletes all project resources; re-run with CONFIRM=yes"
check_aws

run() { echo "+ $*"; "$@" || echo "  (failed, continuing)"; }

if [ -n "${INSTANCE_ID:-}" ]; then
  log "Terminating instance $INSTANCE_ID"
  run "$AWS" ec2 terminate-instances --instance-ids "$INSTANCE_ID" --output text
  run "$AWS" ec2 wait instance-terminated --instance-ids "$INSTANCE_ID"
fi

if [ -n "${EIP_ALLOC_ID:-}" ]; then
  log "Releasing Elastic IP $EIP_ALLOC_ID"
  run "$AWS" ec2 release-address --allocation-id "$EIP_ALLOC_ID"
fi

for v in "${RESTORED_VOLUME_ID:-}" "${DATA_VOLUME_ID:-}"; do
  [ -n "$v" ] || continue
  log "Deleting volume $v"
  run "$AWS" ec2 delete-volume --volume-id "$v"
done

log "Deleting project snapshots"
for s in $("$AWS" ec2 describe-snapshots --owner-ids self --filters "Name=tag:Project,Values=$PROJECT" \
            --query 'Snapshots[].SnapshotId' --output text); do
  run "$AWS" ec2 delete-snapshot --snapshot-id "$s"
done

if [ -n "${S3_BUCKET:-}" ]; then
  log "Emptying (all versions and delete markers) and deleting bucket $S3_BUCKET"
  for kind in Versions DeleteMarkers; do
    "$AWS" s3api list-object-versions --bucket "$S3_BUCKET" \
      --query "$kind[].[Key,VersionId]" --output text 2>/dev/null | while read -r key ver; do
        [ -n "$key" ] && [ "$key" != "None" ] && run "$AWS" s3api delete-object --bucket "$S3_BUCKET" --key "$key" --version-id "$ver" >/dev/null
      done
  done
  run "$AWS" s3api delete-bucket --bucket "$S3_BUCKET"
fi

log "Deleting key pair (local file $KEY_FILE is kept; delete it yourself if no longer needed)"
run "$AWS" ec2 delete-key-pair --key-name "${PROJECT}-key"

[ -n "${SG_ID:-}" ] && { log "Deleting security group"; run "$AWS" ec2 delete-security-group --group-id "$SG_ID"; }

for rt in "${PUBLIC_RT_ID:-}" "${PRIVATE_RT_ID:-}"; do
  [ -n "$rt" ] || continue
  log "Deleting route table $rt"
  for a in $("$AWS" ec2 describe-route-tables --route-table-ids "$rt" \
              --query 'RouteTables[0].Associations[?!Main].RouteTableAssociationId' --output text); do
    run "$AWS" ec2 disassociate-route-table --association-id "$a"
  done
  run "$AWS" ec2 delete-route-table --route-table-id "$rt"
done

for sn in "${PUBLIC_SUBNET_ID:-}" "${PRIVATE_SUBNET_ID:-}"; do
  [ -n "$sn" ] && { log "Deleting subnet $sn"; run "$AWS" ec2 delete-subnet --subnet-id "$sn"; }
done

if [ -n "${IGW_ID:-}" ]; then
  log "Detaching and deleting Internet Gateway"
  run "$AWS" ec2 detach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID"
  run "$AWS" ec2 delete-internet-gateway --internet-gateway-id "$IGW_ID"
fi

[ -n "${VPC_ID:-}" ] && { log "Deleting VPC"; run "$AWS" ec2 delete-vpc --vpc-id "$VPC_ID"; }

log "Verification: resources still tagged Project=$PROJECT (expect none, or only 'terminated')"
"$AWS" ec2 describe-instances --filters "Name=tag:Project,Values=$PROJECT" \
  --query 'Reservations[].Instances[].[InstanceId,State.Name]' --output text
"$AWS" ec2 describe-volumes --filters "Name=tag:Project,Values=$PROJECT" --query 'Volumes[].VolumeId' --output text
"$AWS" ec2 describe-vpcs --filters "Name=tag:Project,Values=$PROJECT" --query 'Vpcs[].VpcId' --output text
"$AWS" ec2 describe-addresses --query 'Addresses[].PublicIp' --output text   # idle Elastic IPs cost money
mv "$STATE_FILE" "$STATE_FILE.cleaned-$(date +%s)"
echo "cleanup finished"
