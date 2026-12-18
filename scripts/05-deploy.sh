#!/usr/bin/env bash
# 05-deploy.sh - copy the project to the instance, create .env ON the instance, build and start Compose (R1, R6).
#
# Secrets: POSTGRES_PASSWORD and STAFF_TOKEN are generated on the instance with openssl and stay in
#          /opt/campus-lab-hub/.env (mode 600). They never pass through this machine or the repository.
#          Read the staff token when needed with:  ssh ... "grep STAFF_TOKEN /opt/campus-lab-hub/.env"
# Expected: proxy, app, mcp and db containers up; https://<PUBLIC_HOST>/health returns 200; demo data seeded.
# Bonus: PUBLIC_HOST (from 10-https.sh) is written into .env on every deploy so Caddy serves that name.

source "$(dirname "$0")/lib.sh"
check_aws
need PUBLIC_IP S3_BUCKET

APP_DIR=/opt/campus-lab-hub

log "Packaging source (no .env, no data, no venv)"
TARBALL="$(mktemp -d)/app.tgz"
tar -czf "$TARBALL" -C "$ROOT_DIR" app mcpserver Dockerfile compose.yaml Caddyfile requirements.txt .dockerignore \
  .env.example scripts/set-gemini-key.sh
scp -i "$KEY_FILE" -o StrictHostKeyChecking=accept-new -q "$TARBALL" "ec2-user@$PUBLIC_IP:/tmp/app.tgz"

log "Unpacking, writing .env on the instance, building and starting"
PUBLIC_HOST="${PUBLIC_HOST:-${PUBLIC_IP//./-}.sslip.io}"
ssh_ec2 "APP_DIR=$APP_DIR S3_BUCKET=$S3_BUCKET REGION=$AWS_DEFAULT_REGION PUBLIC_HOST=$PUBLIC_HOST" 'bash -s' <<'REMOTE'
set -euo pipefail
mkdir -p "$APP_DIR" && tar -xzf /tmp/app.tgz -C "$APP_DIR" && cd "$APP_DIR"
if [ ! -f .env ]; then
  umask 077
  cat > .env <<EOF
POSTGRES_DB=labhub
POSTGRES_USER=labhub
POSTGRES_PASSWORD=$(openssl rand -hex 24)
STAFF_TOKEN=$(openssl rand -hex 24)
S3_BUCKET=$S3_BUCKET
AWS_REGION=$REGION
PRESIGN_EXPIRY=300
DATA_DIR=/data
EOF
  echo ".env created (values not shown)"
fi
umask 077
grep -v '^PUBLIC_HOST=' .env > .env.tmp || true
echo "PUBLIC_HOST=$PUBLIC_HOST" >> .env.tmp && mv .env.tmp .env
install -m 700 scripts/set-gemini-key.sh set-gemini-key.sh && rm -rf scripts
sudo mkdir -p /data/caddy
mountpoint -q /data || { echo "/data is not mounted - run 04-ebs.sh first"; exit 1; }
docker compose up -d --build
for i in $(seq 1 60); do
  s=$(docker inspect -f '{{.State.Health.Status}}' campus-lab-hub-app-1 2>/dev/null || true)
  [ "$s" = healthy ] && break; sleep 5
done
docker compose ps
docker compose exec -T app python -m app.seed
docker compose exec -T app curl -fsS http://localhost:8000/health; echo
REMOTE

log "Public HTTPS check from this machine (first deploy: Caddy may need ~30 s for the certificate)"
for i in $(seq 1 12); do
  curl -fsS -w '  [HTTP %{http_code}]\n' "https://$PUBLIC_HOST/health" && break
  sleep 10
done
echo "App URL: https://$PUBLIC_HOST/    MCP URL: https://$PUBLIC_HOST/mcp"
