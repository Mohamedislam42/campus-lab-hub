#!/usr/bin/env bash
# 04-ebs.sh - separate EBS data volume, attached in the same AZ, formatted and mounted at /data (R4).
#
# Inputs:   VOLUME_SIZE (optional, GiB, default 10)
# Expected: volume in-use on the instance; XFS file system mounted at /data and listed in /etc/fstab
#           by UUID with "nofail", so it is remounted after a stop/start. Postgres files live in /data/pgdata.

source "$(dirname "$0")/lib.sh"
check_aws
need INSTANCE_ID AZ PUBLIC_IP

VOLUME_SIZE="${VOLUME_SIZE:-10}"

if [ -z "${DATA_VOLUME_ID:-}" ]; then
  log "Creating ${VOLUME_SIZE} GiB gp3 volume in $AZ"
  DATA_VOLUME_ID=$("$AWS" ec2 create-volume --availability-zone "$AZ" --size "$VOLUME_SIZE" --volume-type gp3 \
    --tag-specifications "$(tags volume ${PROJECT}-data)" --query VolumeId --output text)
  "$AWS" ec2 wait volume-available --volume-ids "$DATA_VOLUME_ID"
  save DATA_VOLUME_ID "$DATA_VOLUME_ID"
fi

STATE=$("$AWS" ec2 describe-volumes --volume-ids "$DATA_VOLUME_ID" --query 'Volumes[0].State' --output text)
if [ "$STATE" = "available" ]; then
  log "Attaching $DATA_VOLUME_ID to $INSTANCE_ID as /dev/sdf"
  "$AWS" ec2 attach-volume --volume-id "$DATA_VOLUME_ID" --instance-id "$INSTANCE_ID" --device /dev/sdf >/dev/null
  "$AWS" ec2 wait volume-in-use --volume-ids "$DATA_VOLUME_ID"
fi

log "Formatting (only if empty) and mounting at /data"
# On Nitro instances the volume appears as /dev/nvmeXn1; its serial number is the volume ID without the dash.
ssh_ec2 "VOL=${DATA_VOLUME_ID/-/}" 'bash -s' <<'REMOTE'
set -euo pipefail
for i in $(seq 1 30); do
  DEV=$(lsblk -dpno NAME,SERIAL | awk -v v="$VOL" '$2==v {print $1}')
  [ -n "$DEV" ] && break; sleep 2
done
[ -n "$DEV" ] || { echo "volume $VOL not visible"; exit 1; }
echo "data volume device: $DEV"
if ! sudo blkid "$DEV" >/dev/null 2>&1; then
  echo "no file system found -> mkfs.xfs"
  sudo mkfs.xfs -q "$DEV"
fi
UUID=$(sudo blkid -s UUID -o value "$DEV")
sudo mkdir -p /data
grep -q "$UUID" /etc/fstab || echo "UUID=$UUID /data xfs defaults,nofail 0 2" | sudo tee -a /etc/fstab
mountpoint -q /data || sudo mount /data
sudo mkdir -p /data/pgdata
df -hT /data
lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINT,SERIAL
REMOTE
