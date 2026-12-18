#!/usr/bin/env bash
# 11-tokens.sh - create per-user bearer tokens ON the instance (bonus: MCP + agent auth).
#
#   USERS="mohamed:technician demo-viewer:viewer" bash scripts/11-tokens.sh
#
# For each name:role a random token (clh_ + 48 hex) is generated on the server and saved to
# /opt/campus-lab-hub/tokens/<name>.token (mode 600). Only its SHA-256 hash goes into API_USERS in
# .env, so the app and logs never hold the token itself. Existing tokens are kept; ROTATE=yes
# replaces them. Tokens are never printed here. To give one to a person, run (they copy it once):
#   ssh -i ~/.ssh/campus-lab-hub-key.pem ec2-user@<ip> cat /opt/campus-lab-hub/tokens/<name>.token
# Revoke: delete the .token file and re-run this script (API_USERS is rebuilt from the files).

source "$(dirname "$0")/lib.sh"
need PUBLIC_IP
USERS="${USERS:-technician-demo:technician viewer-demo:viewer}"
for u in $USERS; do
  [[ "$u" =~ ^[a-z0-9][a-z0-9._-]{1,30}:(viewer|technician)$ ]] || die "bad entry '$u' (want name:viewer|technician)"
done

ssh_ec2 "USERS='$USERS' ROTATE='${ROTATE:-no}'" 'bash -s' <<'REMOTE'
set -euo pipefail
cd /opt/campus-lab-hub
umask 077
mkdir -p tokens
for u in $USERS; do
  name=${u%%:*}; role=${u##*:}
  if [ ! -f "tokens/$name.token" ] || [ "$ROTATE" = yes ]; then
    printf 'clh_%s' "$(openssl rand -hex 24)" > "tokens/$name.token"
    echo "token created: $name ($role)"
  else
    echo "token kept:    $name ($role)"
  fi
  echo "$role" > "tokens/$name.role"
done
# Rebuild API_USERS from every token file still present (deleting a file revokes that user)
entries=""
for f in tokens/*.token; do
  [ -e "$f" ] || continue
  name=$(basename "$f" .token)
  role=$(cat "tokens/$name.role" 2>/dev/null || echo viewer)
  hash=$(sha256sum < "$f" | cut -d' ' -f1)
  entries="${entries:+$entries,}$name:$role:$hash"
done
grep -v '^API_USERS=' .env > .env.tmp || true
echo "API_USERS=$entries" >> .env.tmp
mv .env.tmp .env
docker compose up -d app >/dev/null 2>&1 || true
echo "users now: $(echo "$entries" | tr ',' '\n' | cut -d: -f1,2 | tr '\n' ' ')"
REMOTE
