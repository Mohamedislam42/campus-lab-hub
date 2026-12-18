#!/usr/bin/env bash
# 07-snapshot-restore.sh - EBS backup and verified restore (R4, T5).
#
# Steps:    1. write a marker file to /data and flush it
#           2. snapshot the data volume and wait until it completes
#           3. create a NEW volume from the snapshot in the same AZ, attach it as /dev/sdg
#           4. mount it read-only at /mnt/restore and compare the marker file + list pgdata
#           5. unmount, detach and delete the temporary restored volume (snapshot is kept)
# Expected: "RESTORE VERIFIED" with identical marker content.

source "$(dirname "$0")/lib.sh"
check_aws
need INSTANCE_ID DATA_VOLUME_ID AZ

MARKER="restore-test $(date -u +%Y-%m-%dT%H:%M:%SZ) $RANDOM"

log "1. Writing marker to /data/restore-test.txt"
ssh_ec2 "echo '$MARKER' | sudo tee /data/restore-test.txt >/dev/null && sync && cat /data/restore-test.txt"

log "2. Creating snapshot of $DATA_VOLUME_ID"
SNAPSHOT_ID=$("$AWS" ec2 create-snapshot --volume-id "$DATA_VOLUME_ID" \
  --description "$PROJECT data volume backup" \
  --tag-specifications "$(tags snapshot ${PROJECT}-data-snap)" --query SnapshotId --output text)
save SNAPSHOT_ID "$SNAPSHOT_ID"
START=$(date +%s)
"$AWS" ec2 wait snapshot-completed --snapshot-ids "$SNAPSHOT_ID"
echo "snapshot $SNAPSHOT_ID completed in $(( $(date +%s) - START )) s (measured)"

log "3. Restoring snapshot to a new volume"
RESTORED_VOLUME_ID=$("$AWS" ec2 create-volume --snapshot-id "$SNAPSHOT_ID" --availability-zone "$AZ" \
  --volume-type gp3 --tag-specifications "$(tags volume ${PROJECT}-restored)" --query VolumeId --output text)
save RESTORED_VOLUME_ID "$RESTORED_VOLUME_ID"
"$AWS" ec2 wait volume-available --volume-ids "$RESTORED_VOLUME_ID"
"$AWS" ec2 attach-volume --volume-id "$RESTORED_VOLUME_ID" --instance-id "$INSTANCE_ID" --device /dev/sdg >/dev/null
"$AWS" ec2 wait volume-in-use --volume-ids "$RESTORED_VOLUME_ID"

log "4. Mounting restored volume read-only and comparing"
ssh_ec2 "VOL=${RESTORED_VOLUME_ID/-/} EXPECT='$MARKER'" 'bash -s' <<'REMOTE'
set -euo pipefail
for i in $(seq 1 30); do
  DEV=$(lsblk -dpno NAME,SERIAL | awk -v v="$VOL" '$2==v {print $1}'); [ -n "$DEV" ] && break; sleep 2
done
sudo mkdir -p /mnt/restore
# nouuid: the restored XFS file system has the same UUID as the live /data volume
sudo mount -o ro,nouuid "$DEV" /mnt/restore
GOT=$(cat /mnt/restore/restore-test.txt)
echo "original : $EXPECT"; echo "restored : $GOT"
sudo ls /mnt/restore/pgdata | head -5
[ "$GOT" = "$EXPECT" ] && echo "RESTORE VERIFIED" || { echo "RESTORE MISMATCH"; exit 1; }
sudo umount /mnt/restore
REMOTE

log "5. Removing the temporary restored volume (snapshot $SNAPSHOT_ID is kept)"
"$AWS" ec2 detach-volume --volume-id "$RESTORED_VOLUME_ID" >/dev/null
"$AWS" ec2 wait volume-available --volume-ids "$RESTORED_VOLUME_ID"
"$AWS" ec2 delete-volume --volume-id "$RESTORED_VOLUME_ID"
save RESTORED_VOLUME_ID ""
echo "done"
