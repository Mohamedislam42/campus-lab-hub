#!/usr/bin/env bash
# 08-tests.sh - automated verification T1-T4, T6 (network + IAM), T8 against the deployed stack.
# T5 = 07-snapshot-restore.sh, T7 = 06-checks.sh. The "SSH from an unauthorised network" part of T6
# needs a second network and is run by hand (see docs/test-results.md).
#
# Staff requests run ON the instance, reading STAFF_TOKEN from /opt/campus-lab-hub/.env, and go to the
# public URL; the token is never printed. Presigned URLs are printed with their signature/token redacted.
# Output: evidence/tests-<UTC timestamp>.log. Exit code 1 if any test fails.

source "$(dirname "$0")/lib.sh"
check_aws
need PUBLIC_IP S3_BUCKET INSTANCE_ID

BASE="https://${PUBLIC_HOST:-$PUBLIC_IP}"   # HTTPS via Caddy since the bonus (10-https.sh)
OUT="$EVIDENCE_DIR/tests-$(date -u +%Y%m%dT%H%M%SZ).log"
FAILS=0
redact() { sed -E 's/\?X-Amz-[^"[:space:]]*/?X-Amz-...(signature and token redacted)/g'; }
result() {  # result ID PASS|FAIL "actual"
  printf -- '-> %s: %s | actual: %s\n' "$1" "$2" "$3"
  [ "$2" = PASS ] || FAILS=$((FAILS+1))
}
header() { printf '\n==================== %s ====================\nGoal: %s\nExpected: %s\n' "$1" "$2" "$3"; }

# Runs a staff API call on the instance. $1 = curl args after the token header.
staff() { ssh_ec2 "set -a; . /opt/campus-lab-hub/.env; set +a; curl -sS -H \"X-Staff-Token: \$STAFF_TOKEN\" $1"; }

exec > >(tee "$OUT") 2>&1
echo "# Test run $(date -u '+%Y-%m-%d %H:%M:%S UTC') against $BASE"

# Two small, valid PDF certificates (the app checks the %PDF- magic bytes)
ssh_ec2 "printf '%%PDF-1.4\n%% Calibration certificate OSC-002 v1\n%%%%EOF\n' > /tmp/cert-v1.pdf;
         printf '%%PDF-1.4\n%% Calibration certificate OSC-002 v2 (corrected)\n%%%%EOF\n' > /tmp/cert-v2.pdf"

# ---------------------------------------------------------------- T1
header T1-Reachability "a user reaches the EC2 app and completes a workflow (staff records a calibration; a viewer finds it)" \
  "home page 200; search returns OSC-002; staff POST 201; viewer sees the new log"
CODE=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/"); echo "GET / -> $CODE"
curl -sS "$BASE/equipment?asset_code=OSC-002" | tee /tmp/t1-search.json; echo
EQ_ID=$(python -c 'import json,sys; print(json.load(open(sys.argv[1]))[0]["id"])' "$(native_path /tmp/t1-search.json)")
echo "equipment id = $EQ_ID"
echo "Staff: POST /equipment/$EQ_ID/logs (CALIBRATION + certificate PDF)"
staff "-o /tmp/t1-log.json -w '%{http_code}' -F event_type=CALIBRATION -F event_date=$(date -u +%F) \
       -F performed_by='T1 test technician' -F notes='Annual calibration, within tolerance' \
       -F file=@/tmp/cert-v1.pdf $BASE/equipment/$EQ_ID/logs" | tee /tmp/t1-code; echo
LOG_ID=$(ssh_ec2 "python3 -c 'import json; print(json.load(open(\"/tmp/t1-log.json\"))[\"id\"])'")
echo "created log id = $LOG_ID"; save TEST_LOG_ID "$LOG_ID"; save TEST_EQ_ID "$EQ_ID"
curl -sS "$BASE/equipment/$EQ_ID" | python -m json.tool | head -30
SEEN=$(curl -sS "$BASE/equipment/$EQ_ID" | grep -c "T1 test technician" || true)
[ "$CODE" = 200 ] && [ "$(cat /tmp/t1-code)" = 201 ] && [ "$SEEN" -ge 1 ] \
  && result T1 PASS "home 200, POST 201, log visible to viewer" \
  || result T1 FAIL "home $CODE, POST $(cat /tmp/t1-code), seen=$SEEN"

echo; echo "Negative check: staff endpoint without token"
NOTOK=$(curl -s -o /dev/null -w '%{http_code}' -X POST -F event_type=REPAIR -F event_date=2026-12-18 \
        -F performed_by=x "$BASE/equipment/$EQ_ID/logs"); echo "POST without X-Staff-Token -> $NOTOK"
[ "$NOTOK" = 401 ] && result T1b PASS "401 without token" || result T1b FAIL "$NOTOK"

# ---------------------------------------------------------------- T2
header T2-Container-cooperation "app and db cooperate over the Compose network; status, health, logs shown" \
  "both containers healthy; app resolves db on labnet; db port not published; /health db=ok"
ssh_ec2 'cd /opt/campus-lab-hub
  docker compose ps
  echo; echo "--- app resolves db by service name on labnet:"; docker compose exec -T app getent hosts db
  echo "--- db readiness from inside db container:"; docker compose exec -T db sh -c "pg_isready -h 127.0.0.1 -U \$POSTGRES_USER"
  echo "--- networks:"; docker network inspect campus-lab-hub_labnet -f "{{range .Containers}}{{.Name}} {{.IPv4Address}}{{println}}{{end}}"
  echo "--- host listeners (expect :443, no :5432/:8000/:8001):"; sudo ss -ltn | grep -E ":(80|443|5432|8000|8001)\b" || true
  echo "--- health status:"; for c in app db; do docker inspect -f "{{.Name}} {{.State.Health.Status}}" campus-lab-hub-$c-1; done
  echo "--- last app log lines:"; docker compose logs --tail 5 app'
H=$(curl -sS "$BASE/health"); echo "public /health -> $H"
APPH=$(ssh_ec2 'docker inspect -f "{{.State.Health.Status}}" campus-lab-hub-app-1 campus-lab-hub-db-1' | sort -u | tr '\n' ' ')
L5432=$(ssh_ec2 'sudo ss -ltn | grep -c ":5432\b" || true')
[ "$APPH" = "healthy " ] && [ "$L5432" = 0 ] && echo "$H" | grep -q '"db":"ok"' \
  && result T2 PASS "both healthy, db reached over labnet, 5432 not on host" \
  || result T2 FAIL "health=$APPH host5432=$L5432"

# ---------------------------------------------------------------- T4 (before T3 so T3 also covers the file)
header T4-Storage-protection "S3 versioning keeps the previous certificate; access only via presigned URL" \
  "PUT v2 -> 2 versions; presigned latest + old version 200; plain object URL 403"
staff "-o /dev/null -w 'PUT certificate v2 -> %{http_code}\n' -X PUT -F file=@/tmp/cert-v2.pdf $BASE/logs/$LOG_ID/certificate"
curl -sS "$BASE/logs/$LOG_ID/certificate/versions" | tee /tmp/t4-versions.json | python -m json.tool
NVER=$(python -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["versions"]))' "$(native_path /tmp/t4-versions.json)")
OLD_VER=$(python -c 'import json,sys; print([v["version_id"] for v in json.load(open(sys.argv[1]))["versions"] if not v["is_latest"]][0])' "$(native_path /tmp/t4-versions.json)")
KEY=$(python -c 'import json,sys; print(json.load(open(sys.argv[1]))["key"])' "$(native_path /tmp/t4-versions.json)")
echo "AWS CLI view of the same object:"
"$AWS" s3api list-object-versions --bucket "$S3_BUCKET" --prefix "$KEY" \
  --query 'Versions[].{Version:VersionId,Latest:IsLatest,Size:Size,Modified:LastModified}' --output table
URL=$(curl -sS "$BASE/logs/$LOG_ID/certificate" | python -c 'import json,sys; print(json.load(sys.stdin)["url"])')
URL_OLD=$(curl -sS "$BASE/logs/$LOG_ID/certificate?version_id=$OLD_VER" | python -c 'import json,sys; print(json.load(sys.stdin)["url"])')
echo "presigned (latest): $URL" | redact
C_NEW=$(curl -s -o /tmp/t4-new.pdf -w '%{http_code}' "$URL"); echo "GET presigned latest -> $C_NEW : $(sed -n 2p /tmp/t4-new.pdf)"
C_OLD=$(curl -s -o /tmp/t4-old.pdf -w '%{http_code}' "$URL_OLD"); echo "GET presigned old version -> $C_OLD : $(sed -n 2p /tmp/t4-old.pdf)"
PLAIN="https://$S3_BUCKET.s3.amazonaws.com/$KEY"
C_PLAIN=$(curl -s -o /dev/null -w '%{http_code}' "$PLAIN"); echo "GET plain object URL (no signature) -> $C_PLAIN"
[ "$NVER" -ge 2 ] && [ "$C_NEW" = 200 ] && [ "$C_OLD" = 200 ] && [ "$C_PLAIN" = 403 ] \
  && result T4 PASS "$NVER versions; presigned 200/200; unsigned 403" \
  || result T4 FAIL "versions=$NVER new=$C_NEW old=$C_OLD plain=$C_PLAIN"

# ---------------------------------------------------------------- T3
header T3-Persistence "the saved record and file survive recreation of both containers" \
  "after 'docker compose up -d --force-recreate' the T1 log and its certificate are still there"
ssh_ec2 'cd /opt/campus-lab-hub; docker compose ps --format "{{.Name}} created {{.CreatedAt}}"
  docker compose up -d --force-recreate
  for i in $(seq 1 40); do [ "$(docker inspect -f "{{.State.Health.Status}}" campus-lab-hub-app-1)" = healthy ] && break; sleep 3; done
  docker compose ps --format "{{.Name}} created {{.CreatedAt}} {{.Status}}"'
SEEN=$(curl -sS "$BASE/equipment/$EQ_ID" | grep -c "T1 test technician" || true)
URL=$(curl -sS "$BASE/logs/$LOG_ID/certificate" | python -c 'import json,sys; print(json.load(sys.stdin)["url"])')
C=$(curl -s -o /dev/null -w '%{http_code}' "$URL")
echo "log still listed: $SEEN ; certificate download -> $C"
[ "$SEEN" -ge 1 ] && [ "$C" = 200 ] && result T3 PASS "record and certificate present after recreate" \
  || result T3 FAIL "seen=$SEEN cert=$C"

# ---------------------------------------------------------------- T6 network + IAM
header T6-Security "1 allowed path, 2+ blocked paths, IAM allow/deny" \
  "HTTPS 443 open; TCP 80, 5432 and 8000 from internet blocked; SSH from other networks blocked (manual); S3 allowed, iam:CreateUser denied"
H=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$BASE/health"); echo "allowed: HTTPS 443 from internet -> $H"
if timeout 8 bash -c "echo > /dev/tcp/$PUBLIC_IP/80" 2>/dev/null; then P80=open; else P80=blocked; fi
echo "blocked: TCP $PUBLIC_IP:80 from internet -> $P80"
if timeout 8 bash -c "echo > /dev/tcp/$PUBLIC_IP/5432" 2>/dev/null; then P=open; else P="blocked (no response within 8 s)"; fi
echo "blocked: TCP $PUBLIC_IP:5432 from internet -> $P"
if timeout 8 bash -c "echo > /dev/tcp/$PUBLIC_IP/8000" 2>/dev/null; then P8=open; else P8="blocked"; fi
echo "blocked: TCP $PUBLIC_IP:8000 (container port) from internet -> $P8"
echo "security group rules:"
"$AWS" ec2 describe-security-groups --group-ids "$SG_ID" --query \
  'SecurityGroups[0].IpPermissions[].{Port:FromPort,Proto:IpProtocol,Sources:IpRanges[].CidrIp}' --output json \
  | sed -E 's/"[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\/32"/"<admin-ip>\/32"/'
echo "IAM from the instance (instance profile credentials):"
ssh_ec2 "aws sts get-caller-identity --query Arn --output text | sed -E 's/[0-9]{12}/<acct>/'
  echo '-- allowed: s3api list-object-versions'
  aws s3api list-object-versions --bucket $S3_BUCKET --query 'length(Versions)' --output text
  echo '-- denied: iam create-user'
  aws iam create-user --user-name t6-denied-test 2>&1 | sed -E 's/[0-9]{12}/<acct>/g' | tail -1" | tee /tmp/t6-iam.txt
DENIED=$(grep -c "AccessDenied" /tmp/t6-iam.txt || true)
[ "$H" = 200 ] && [[ "$P" == blocked* ]] && [ "$P80" = blocked ] && [ "$DENIED" -ge 1 ] \
  && result T6 PASS "443 allowed; 80, 5432 and 8000 blocked; iam:CreateUser AccessDenied" \
  || result T6 FAIL "http=$H 5432=$P denied=$DENIED"

# ---------------------------------------------------------------- T8
header T8-Operational-failure "diagnose and recover a crashed and a stopped app container" \
  "(a) killed process is restarted automatically by the restart policy; (b) stopped container -> site down -> diagnosed -> restored"
echo "(a) kill -9 the app process from the host (a real crash; 'docker kill' would count as a manual stop)"
ssh_ec2 'sudo kill -9 $(docker inspect -f "{{.State.Pid}}" campus-lab-hub-app-1); sleep 2
  docker inspect -f "after kill: status={{.State.Status}} restarts={{.RestartCount}}" campus-lab-hub-app-1
  for i in $(seq 1 40); do [ "$(docker inspect -f "{{.State.Health.Status}}" campus-lab-hub-app-1)" = healthy ] && break; sleep 2; done
  docker inspect -f "recovered: status={{.State.Status}} health={{.State.Health.Status}} restarts={{.RestartCount}}" campus-lab-hub-app-1'
echo; echo "(b) stop the app container (no automatic restart after a manual stop)"
ssh_ec2 'docker stop campus-lab-hub-app-1 >/dev/null'
DOWN=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$BASE/health" || true); echo "symptom: public /health -> ${DOWN:-no response}"
echo "diagnosis:"
ssh_ec2 'cd /opt/campus-lab-hub; docker compose ps -a --format "{{.Name}} {{.Status}}"; docker compose logs --tail 3 app'
START=$(date +%s)
ssh_ec2 'cd /opt/campus-lab-hub; docker compose up -d app >/dev/null 2>&1
  for i in $(seq 1 60); do [ "$(docker inspect -f "{{.State.Health.Status}}" campus-lab-hub-app-1)" = healthy ] && break; sleep 1; done'
UP=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/health"); REC=$(( $(date +%s) - START ))
echo "recovery: docker compose up -d app -> /health $UP after ${REC}s (measured, includes health check)"
[ "$UP" = 200 ] && [ "$DOWN" != 200 ] && result T8 PASS "down detected, recovered in ${REC}s" \
  || result T8 FAIL "down=$DOWN up=$UP"

printf '\n==================== SUMMARY: %s failed ====================\n' "$FAILS"
echo "saved: $OUT"
[ "$FAILS" -eq 0 ]
