#!/usr/bin/env bash
# 05-deploy.sh - copy the project to the instance, create .env ON the instance, build and start Compose (R1, R6).
#
# Secrets: POSTGRES_PASSWORD and STAFF_TOKEN are generated on the instance with openssl and stay in
#          /opt/campus-lab-hub/.env (mode 600). They never pass through this machine or the repository.
#          Read the staff token when needed with:  ssh ... "grep STAFF_TOKEN /opt/campus-lab-hub/.env"
# Expected: app and db containers healthy; http://<PUBLIC_IP>/health returns 200; demo data seeded.

source "$(dirname "$0")/lib.sh"
check_aws
need PUBLIC_IP S3_BUCKET

APP_DIR=/opt/campus-lab-hub

log "Packaging source (no .env, no data, no venv)"
TARBALL="$(mktemp -d)/app.tgz"
tar -czf "$TARBALL" -C "$ROOT_DIR" app Dockerfile compose.yaml requirements.txt .dockerignore .env.example
scp -i "$KEY_FILE" -o StrictHostKeyChecking=accept-new -q "$TARBALL" "ec2-user@$PUBLIC_IP:/tmp/app.tgz"

log "Unpacking, writing .env on the instance, building and starting"
ssh_ec2 "APP_DIR=$APP_DIR S3_BUCKET=$S3_BUCKET REGION=$AWS_DEFAULT_REGION" 'bash -s' <<'REMOTE'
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
mountpoint -q /data || { echo "/data is not mounted - run 04-ebs.sh first"; exit 1; }
docker compose up -d --build
for i in $(seq 1 60); do
  s=$(docker inspect -f '{{.State.Health.Status}}' campus-lab-hub-app-1 2>/dev/null || true)
  [ "$s" = healthy ] && break; sleep 5
done
docker compose ps
docker compose exec -T app python -m app.seed
curl -fsS http://localhost/health; echo
REMOTE

log "Public check from this machine"
curl -fsS -w '  [HTTP %{http_code}]\n' "http://$PUBLIC_IP/health"
echo "App URL: http://$PUBLIC_IP/"
