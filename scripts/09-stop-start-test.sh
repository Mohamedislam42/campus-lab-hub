#!/usr/bin/env bash
# 09-stop-start-test.sh - prove data survives an EC2 stop/start (R4).
#
# Steps:    count calibration logs via the public API -> stop instance -> start instance ->
#           refresh PUBLIC_IP (it changes) -> wait for /health -> count again; check /data is mounted.
# Expected: same log count before and after; /data mounted from fstab; containers back automatically
#           (restart: unless-stopped) without any manual docker command.

source "$(dirname "$0")/lib.sh"
check_aws
need INSTANCE_ID PUBLIC_IP TEST_EQ_ID

count() { curl -fsS "https://$1/equipment/$TEST_EQ_ID" | python -c 'import json,sys; print(len(json.load(sys.stdin)["logs"]))'; }

BEFORE=$(count "${PUBLIC_HOST:-$PUBLIC_IP}"); OLD_IP=$PUBLIC_IP
echo "before: equipment $TEST_EQ_ID has $BEFORE log entries"

log "Stopping $INSTANCE_ID"
"$AWS" ec2 stop-instances --instance-ids "$INSTANCE_ID" --output text >/dev/null
"$AWS" ec2 wait instance-stopped --instance-ids "$INSTANCE_ID"
log "Starting $INSTANCE_ID"
START=$(date +%s)
"$AWS" ec2 start-instances --instance-ids "$INSTANCE_ID" --output text >/dev/null
"$AWS" ec2 wait instance-running --instance-ids "$INSTANCE_ID"
PUBLIC_IP=$("$AWS" ec2 describe-instances --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
save PUBLIC_IP "$PUBLIC_IP"
[ "$PUBLIC_IP" != "$OLD_IP" ] && echo "public IP changed after stop/start (expected without an Elastic IP)" \
  || echo "public IP unchanged after stop/start (Elastic IP from 10-https.sh)"

for i in $(seq 1 60); do
  curl -fsS --max-time 5 "https://${PUBLIC_HOST:-$PUBLIC_IP}/health" >/dev/null 2>&1 && break; sleep 5
done
echo "app answered $(( $(date +%s) - START )) s after start-instances (measured)"
ssh_ec2 'findmnt /data; cd /opt/campus-lab-hub && docker compose ps --format "{{.Name}} {{.Status}}"'
AFTER=$(count "${PUBLIC_HOST:-$PUBLIC_IP}")
echo "after: equipment $TEST_EQ_ID has $AFTER log entries"
[ "$BEFORE" = "$AFTER" ] && echo "PERSISTENCE AFTER STOP/START: PASS" || { echo "FAIL"; exit 1; }
