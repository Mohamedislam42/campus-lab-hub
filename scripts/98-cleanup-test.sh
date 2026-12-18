#!/usr/bin/env bash
# 98-cleanup-test.sh - test 99-cleanup.sh on a THROWAWAY stack, without touching the real one (R8).
#
# Uses PROJECT=clh-cleanup-test and its own state file, so every name and tag differs from the real
# stack. Creates: VPC, 2 subnets, 2 route tables, IGW, SG (01-network.sh), a versioned bucket holding an
# object with 2 versions (02-s3.sh), a tagged 1 GiB volume and a snapshot of it, plus a key pair. Then runs
# the real 99-cleanup.sh and checks that nothing tagged Project=clh-cleanup-test remains.
# Not covered: terminate-instances (no instance is launched, to save time and credit); that step is a
# single command and is exercised in the final cleanup of the real stack.

set -euo pipefail
export PROJECT=clh-cleanup-test
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export STATE_FILE="$ROOT/state-cleanup-test.env"
export KEY_FILE="$ROOT/.cleanup-test-key.pem"
rm -f "$STATE_FILE"

source "$(dirname "$0")/lib.sh"
check_aws

log "Creating throwaway network and bucket"
bash "$SCRIPTS_DIR/01-network.sh" >/dev/null
bash "$SCRIPTS_DIR/02-s3.sh" >/dev/null
source "$STATE_FILE"

log "Adding an object with two versions"
TMP=$(mktemp); echo v1 > "$TMP"; "$AWS" s3api put-object --bucket "$S3_BUCKET" --key test.txt --body "$(native_path "$TMP")" >/dev/null
echo v2 > "$TMP"; "$AWS" s3api put-object --bucket "$S3_BUCKET" --key test.txt --body "$(native_path "$TMP")" >/dev/null
rm -f "$TMP"

log "Adding a volume, a snapshot and a key pair"
V=$("$AWS" ec2 create-volume --availability-zone "$AZ" --size 1 --volume-type gp3 \
     --tag-specifications "$(tags volume ${PROJECT}-data)" --query VolumeId --output text)
"$AWS" ec2 wait volume-available --volume-ids "$V"; save DATA_VOLUME_ID "$V"
S=$("$AWS" ec2 create-snapshot --volume-id "$V" --tag-specifications "$(tags snapshot ${PROJECT}-snap)" \
     --query SnapshotId --output text)
"$AWS" ec2 wait snapshot-completed --snapshot-ids "$S"
"$AWS" ec2 create-key-pair --key-name "${PROJECT}-key" --query KeyName --output text >/dev/null

log "BEFORE cleanup: resources of the throwaway stack"
echo "VPC: $VPC_ID  subnets: $PUBLIC_SUBNET_ID $PRIVATE_SUBNET_ID  route tables: $PUBLIC_RT_ID $PRIVATE_RT_ID"
echo "IGW: $IGW_ID  SG: $SG_ID  volume: $V  snapshot: $S  bucket: $S3_BUCKET"
"$AWS" s3api list-object-versions --bucket "$S3_BUCKET" --query 'length(Versions)' --output text | sed 's/^/object versions in bucket: /'

log "Running the real cleanup script"
CONFIRM=yes bash "$SCRIPTS_DIR/99-cleanup.sh"

log "AFTER cleanup: independent verification (every line must say 0 / not found)"
FAIL=0
chk() { printf '%-28s %s\n' "$1" "$2"; case "$2" in 0|"not found") ;; *) FAIL=1 ;; esac; }
chk "VPCs tagged $PROJECT:" "$("$AWS" ec2 describe-vpcs --filters "Name=tag:Project,Values=$PROJECT" --query 'length(Vpcs)' --output text)"
chk "subnets in old VPC:" "$("$AWS" ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC_ID" --query 'length(Subnets)' --output text)"
chk "route tables tagged:" "$("$AWS" ec2 describe-route-tables --filters "Name=tag:Project,Values=$PROJECT" --query 'length(RouteTables)' --output text)"
chk "internet gateways tagged:" "$("$AWS" ec2 describe-internet-gateways --filters "Name=tag:Project,Values=$PROJECT" --query 'length(InternetGateways)' --output text)"
chk "security groups tagged:" "$("$AWS" ec2 describe-security-groups --filters "Name=tag:Project,Values=$PROJECT" --query 'length(SecurityGroups)' --output text)"
chk "volumes tagged:" "$("$AWS" ec2 describe-volumes --filters "Name=tag:Project,Values=$PROJECT" --query 'length(Volumes)' --output text)"
chk "snapshots tagged:" "$("$AWS" ec2 describe-snapshots --owner-ids self --filters "Name=tag:Project,Values=$PROJECT" --query 'length(Snapshots)' --output text)"
chk "key pairs named:" "$("$AWS" ec2 describe-key-pairs --filters "Name=key-name,Values=${PROJECT}-key" --query 'length(KeyPairs)' --output text)"
chk "bucket:" "$("$AWS" s3api head-bucket --bucket "$S3_BUCKET" >/dev/null 2>&1 && echo exists || echo 'not found')"
rm -f "$KEY_FILE" "$ROOT"/state-cleanup-test.env.cleaned-*
[ "$FAIL" = 0 ] && echo "CLEANUP TEST: PASS" || { echo "CLEANUP TEST: FAIL"; exit 1; }
