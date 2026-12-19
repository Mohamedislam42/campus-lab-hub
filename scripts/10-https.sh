#!/usr/bin/env bash
# 10-https.sh - bonus networking: stable address + HTTPS-only exposure.
#
#   1. Elastic IP for the instance, so the HTTPS hostname (and the MCP URL given to Claude/Gemini CLI)
#      survives lab restarts. Hostname = <ip-with-dashes>.sslip.io (free wildcard DNS, no signup).
#   2. Security group: 443 from anywhere; 80 closed (Caddy gets its certificate over 443 with the
#      TLS-ALPN challenge); 22 stays limited to ADMIN_CIDR. App (8000), MCP (8001) and DB (5432)
#      are never published.
# Cost: an Elastic IP attached to a running instance costs the same as the public IPv4 it replaces
#       (~$0.005/h); ~$0.005/h is also charged while the instance is stopped. 99-cleanup.sh releases it.
# Afterwards run 05-deploy.sh (it writes PUBLIC_HOST into the server's .env and restarts Caddy).

source "$(dirname "$0")/lib.sh"
check_aws
need INSTANCE_ID SG_ID

if [ -z "${EIP_ALLOC_ID:-}" ]; then
  log "Allocating an Elastic IP"
  EIP_ALLOC_ID=$("$AWS" ec2 allocate-address --domain vpc \
    --tag-specifications "$(tags elastic-ip "${PROJECT}-eip")" --query AllocationId --output text)
  save EIP_ALLOC_ID "$EIP_ALLOC_ID"
fi
log "Associating $EIP_ALLOC_ID with $INSTANCE_ID"
"$AWS" ec2 associate-address --allocation-id "$EIP_ALLOC_ID" --instance-id "$INSTANCE_ID" \
  --allow-reassociation --output text >/dev/null
EIP=$("$AWS" ec2 describe-addresses --allocation-ids "$EIP_ALLOC_ID" --query 'Addresses[0].PublicIp' --output text)
save PUBLIC_IP "$EIP"
save PUBLIC_HOST "${EIP//./-}.sslip.io"

log "Security group $SG_ID: allow 443, remove 80"
"$AWS" ec2 authorize-security-group-ingress --group-id "$SG_ID" --ip-permissions \
  "IpProtocol=tcp,FromPort=443,ToPort=443,IpRanges=[{CidrIp=0.0.0.0/0,Description=HTTPS app and MCP}]" \
  --output text >/dev/null 2>&1 || echo "  (443 rule already present)"
"$AWS" ec2 revoke-security-group-ingress --group-id "$SG_ID" --protocol tcp --port 80 --cidr 0.0.0.0/0 \
  --output text >/dev/null 2>&1 || echo "  (80 rule already absent)"
"$AWS" ec2 describe-security-groups --group-ids "$SG_ID" \
  --query 'SecurityGroups[0].IpPermissions[].[FromPort,IpRanges[0].CidrIp,IpRanges[0].Description]' --output table \
  | sed -E 's/[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\/32/<admin-ip>\/32/'

echo "Public IP:   $EIP (Elastic)"
echo "HTTPS host:  https://$PUBLIC_HOST/   MCP: https://$PUBLIC_HOST/mcp"
echo "Next: bash scripts/05-deploy.sh"
