#!/usr/bin/env bash
# 12-bonus-tests.sh - security and behaviour tests for the MCP server, HTTPS proxy and agent API.
#
# Runs from the admin machine. Calls that need a token run ON the instance (the token is read from
# /opt/campus-lab-hub/tokens and never printed) but still go through the public HTTPS URL, so they
# exercise the real path: internet -> security group -> Caddy (TLS) -> MCP server -> app API.
# Output: evidence/bonus-tests-<timestamp>.log

source "$(dirname "$0")/lib.sh"
set +e   # run every test even if one fails
need PUBLIC_IP PUBLIC_HOST
OUT="$EVIDENCE_DIR/bonus-tests-$(date -u +%Y%m%dT%H%M%SZ).log"
URL="https://$PUBLIC_HOST/mcp"
fails=0
check() { if [ "$2" = "$3" ]; then echo "PASS  $1 (got $2)"; else echo "FAIL  $1 (expected $3, got $2)"; fails=$((fails+1)); fi; }
rpc() { printf '{"jsonrpc":"2.0","id":1,"method":"%s","params":%s}' "$1" "$2"; }
H=(-H "Content-Type: application/json" -H "Accept: application/json, text/event-stream")
{
echo "# Bonus tests against $URL  ($(date -u +%FT%TZ))"

echo; echo "## B1 Authentication at the MCP endpoint (from the internet)"
check "no Authorization header -> 401" "$(curl -s -o /dev/null -w '%{http_code}' -X POST "${H[@]}" -d "$(rpc tools/list '{}')" "$URL")" 401
check "invalid bearer token -> 401" "$(curl -s -o /dev/null -w '%{http_code}' -X POST "${H[@]}" -H 'Authorization: Bearer clh_not_a_real_token' -d "$(rpc tools/list '{}')" "$URL")" 401
check "wrong scheme (Basic) -> 401" "$(curl -s -o /dev/null -w '%{http_code}' -X POST "${H[@]}" -H 'Authorization: Basic dXNlcjpwYXNz' -d "$(rpc tools/list '{}')" "$URL")" 401
echo "401 response headers:"; curl -s -D - -o /dev/null -X POST "${H[@]}" "$URL" | grep -iE '^(HTTP|www-authenticate|strict-transport)'

echo; echo "## B2 Network exposure (from the internet)"
check "HTTPS 443 /health -> 200" "$(curl -s -o /dev/null -w '%{http_code}' "https://$PUBLIC_HOST/health")" 200
for port in 80 8000 8001 5432; do
  if curl -s -o /dev/null --connect-timeout 5 "http://$PUBLIC_IP:$port/"; then r=open; else r=closed; fi
  check "port $port not reachable" "$r" closed
done
echo "TLS certificate:"
openssl s_client -connect "$PUBLIC_HOST:443" -servername "$PUBLIC_HOST" </dev/null 2>/dev/null \
  | openssl x509 -noout -subject -issuer -enddate | sed 's/^/   /'

echo; echo "## B3-B6 Tool calls with real tokens (run on the instance, via the public URL)"
} 2>&1 | tee "$OUT"

ssh_ec2 "URL='$URL'" 'bash -s' <<'REMOTE' 2>&1 | grep -v "quantum\|store now\|pq.html" | tee -a "$OUT"
set -uo pipefail
cd /opt/campus-lab-hub
TECH=$(cat tokens/technician-demo.token); VIEW=$(cat tokens/viewer-demo.token)
fails=0
check() { if [ "$2" = "$3" ]; then echo "PASS  $1 (got $2)"; else echo "FAIL  $1 (expected $3, got $2)"; fails=$((fails+1)); fi; }
call() { # token method params -> JSON body
  curl -s -X POST "$URL" -H "Content-Type: application/json" -H "Accept: application/json, text/event-stream" \
    -H "Authorization: Bearer $1" -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"$2\",\"params\":$3}"; }
tools() { python3 -c 'import json,sys; print(",".join(t["name"] for t in json.load(sys.stdin)["result"]["tools"]))'; }
field() { python3 -c "import json,sys; r=json.load(sys.stdin)['result']; print($1)"; }

echo "B3 tool discovery depends on the token's role"
check "technician sees 5 tools" "$(call "$TECH" tools/list '{}' | tools)" "search_equipment,get_equipment_history,my_recent_activity,record_calibration,update_equipment_status"
check "viewer sees only the 3 read tools" "$(call "$VIEW" tools/list '{}' | tools)" "search_equipment,get_equipment_history,my_recent_activity"
echo "  schema of record_calibration:"; call "$TECH" tools/list '{}' | python3 -c 'import json,sys
t=[t for t in json.load(sys.stdin)["result"]["tools"] if t["name"]=="record_calibration"][0]
print("   ", json.dumps(t["inputSchema"]["properties"])[:400], "required:", t["inputSchema"]["required"], "annotations:", t.get("annotations"))'

echo "B4 read/write separation and per-user scoping"
R=$(call "$VIEW" tools/call '{"name":"record_calibration","arguments":{"equipment_id":1,"event_date":"2026-12-18","notes":"viewer tries to write"}}')
check "viewer write -> tool error" "$(echo "$R" | field "r['isError']")" True
echo "   message: $(echo "$R" | field "r['content'][0]['text']")"
check "viewer token on app write API -> 403" "$(curl -s -o /dev/null -w '%{http_code}' -X POST "${URL%/mcp}/equipment/1/status" -H "Authorization: Bearer $VIEW" -H 'Content-Type: application/json' -d '{"status":"DUE"}')" 403
check "my_recent_activity reports caller" "$(call "$VIEW" tools/call '{"name":"my_recent_activity","arguments":{}}' | field "json.loads(r['content'][0]['text'])['you']['name']")" viewer-demo

echo "B5 multi-step write by the technician (search -> history -> record), attributed to the caller"
ID=$(call "$TECH" tools/call '{"name":"search_equipment","arguments":{"asset_code":"OSC"}}' | field "json.loads(r['content'][0]['text'])['items'][0]['id']")
echo "   search_equipment(asset_code=OSC) -> id $ID"
N1=$(call "$TECH" tools/call "{\"name\":\"get_equipment_history\",\"arguments\":{\"equipment_id\":$ID}}" | field "len(json.loads(r['content'][0]['text'])['history'])")
W=$(call "$TECH" tools/call "{\"name\":\"record_calibration\",\"arguments\":{\"equipment_id\":$ID,\"event_date\":\"$(date +%F)\",\"notes\":\"MCP bonus test calibration\"}}")
check "record_calibration ok" "$(echo "$W" | field "r['isError']")" False
check "performed_by = token owner" "$(echo "$W" | field "json.loads(r['content'][0]['text'])['created']['performed_by']")" technician-demo
N2=$(call "$TECH" tools/call "{\"name\":\"get_equipment_history\",\"arguments\":{\"equipment_id\":$ID}}" | field "len(json.loads(r['content'][0]['text'])['history'])")
check "history grew by one" "$((N2-N1))" 1

echo "B6 server-side input validation"
for args in '{"equipment_id":0,"event_date":"2026-12-01","notes":"bad id"}' \
            '{"equipment_id":1,"event_date":"2999-01-01","notes":"future date"}' \
            '{"equipment_id":1,"event_date":"2026-12-01","notes":"x"}' \
            '{"equipment_id":1,"event_date":"2026-12-01","notes":"bad type","event_type":"STATUS_CHANGE"}'; do
  R=$(call "$TECH" tools/call "{\"name\":\"record_calibration\",\"arguments\":$args}")
  check "rejected: $args" "$(echo "$R" | field "r['isError']")" True
done
check "unknown status rejected" "$(call "$TECH" tools/call '{"name":"update_equipment_status","arguments":{"equipment_id":1,"status":"BROKEN"}}' | field "r['isError']")" True

echo "B7 audit log: tool, caller, status - and no secrets"
docker logs campus-lab-hub-mcp-1 2>&1 | grep -E 'tool=|auth=' | tail -6 | sed 's/^/   /'
check "tokens never appear in any container log" "$(docker compose logs 2>&1 | grep -c 'clh_[0-9a-f]\{10\}')" 0
echo "REMOTE_FAILS=$fails"
REMOTE

remote_fails=$(grep -o 'REMOTE_FAILS=[0-9]*' "$OUT" | tail -1 | cut -d= -f2)
total=$((fails + ${remote_fails:-1}))
echo; echo "RESULT: $total failure(s). Log: $OUT" | tee -a "$OUT"
