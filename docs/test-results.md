# Test cases and results (Section 8)

Environment: AWS Academy Learner Lab, us-east-1a, EC2 `t3.small` (Amazon Linux 2023), Docker Compose
v2.32.4, deployed with `scripts/01`–`05`. Date of all runs: **2026-12-18** (UTC times are in the evidence files).
Public IP at test time: 13.222.228.196 (changes after stop/start). Home/admin IPs are redacted as `<admin-ip>`.
**Later the same day the bonus moved the site to HTTPS** (`scripts/10-https.sh`): Elastic IP 35.153.86.60,
`https://35-153-86-60.sslip.io/`, security group 443 in and 80 closed. The whole suite was re-run on that setup
(last row below). Rows T1–T8 describe the original port-80 runs.

| ID | Goal | Input / steps | Expected | Actual (measured) | Result | Evidence |
|---|---|---|---|---|---|---|
| T1 | A user reaches the deployed app and completes a workflow | Browser/`curl` `GET /`; search `asset_code=OSC-002`; staff `POST /equipment/2/logs` (CALIBRATION + PDF) with `X-Staff-Token`; viewer `GET /equipment/2` | 200; item found; 201; new log visible | `GET /` 200; search returned OSC-002; POST 201; log "T1 test technician" listed. Without token → **401** | PASS | `evidence/tests-*.log` (T1, T1b) |
| T2 | Two Compose services cooperate; status, logs, health shown | `docker compose ps`; `getent hosts db` from app; `pg_isready` in db; `ss -ltn` on host; `/health` | both healthy; app resolves `db`; no host listener on 5432; `db: ok` | app 172.18.0.3 → db 172.18.0.2 on `labnet`; both `healthy`; host listens only on :80; `/health` = `{"status":"ok","db":"ok","s3":"ok"}` | PASS | `evidence/tests-*.log` (T2) |
| T3 | Saved record and file survive container recreation | `docker compose up -d --force-recreate` (new containers), then read the T1 log and download its certificate | log present; certificate 200 | containers re-created (new creation time); log still listed; certificate download 200 | PASS | `evidence/tests-*.log` (T3) |
| T3b | Data survives EC2 stop/start (R4) | `scripts/09-stop-start-test.sh`: count logs → stop → start → count | same count; `/data` mounted; containers back without manual action | 3 log entries before and after; public IP changed (13.222.228.196 → 34.204.7.53); `/data` mounted from fstab; both containers restarted automatically; app answered **24 s** after `start-instances` | PASS | `evidence/09-stop-start.log` |
| T4 | S3 version history and controlled access | `PUT /logs/15/certificate` with v2 PDF; list versions (API + `aws s3api list-object-versions`); presigned GET latest and old version; unsigned object URL | 2 versions; 200, 200; unsigned 403 | 2 versions (52 B → 64 B); presigned latest 200 ("v2 (corrected)"), old version 200 ("v1"); unsigned URL **403**; links expire after 300 s | PASS | `evidence/tests-*.log` (T4), `evidence/checks-*.log` |
| T5 | EBS snapshot and successful restore | `scripts/07-snapshot-restore.sh`: marker file in `/data` → snapshot → new volume from snapshot → mount read-only → compare | identical marker; pgdata present | snapshot completed in **62 s**; restored marker identical; `PG_VERSION`, `base`, `global` present; temporary volume deleted | PASS | `evidence/07-snapshot-restore.log` |
| T6a | Allowed path | `curl http://<ip>/health` from internet | 200 | 200 | PASS | `evidence/tests-*.log` (T6) |
| T6b | Blocked: database port from internet | TCP connect to `<ip>:5432` (and `:8000`) | no connection | both timed out (no SG rule; 5432 not published) | PASS | `evidence/tests-*.log` (T6) |
| T6c | Blocked: SSH from an unauthorised network | From a mobile hotspot (different public IP): `ssh ec2-user@<ip>` | timeout | `Connection timed out` after 10 s, while HTTP from the same network returned 200 | PASS | `evidence/t6-ssh-unauthorised-network.log` |
| T6d | IAM allowed action | On the instance (LabRole): `aws s3api list-object-versions` | succeeds | returned 2 versions | PASS | `evidence/tests-*.log` (T6) |
| T6e | IAM denied action | On the instance: `aws iam create-user --user-name t6-denied-test` | AccessDenied | `AccessDenied ... not authorized to perform: iam:CreateUser` | PASS | `evidence/tests-*.log` (T6) |
| T7 | AWS CLI and reusable script produce verifiable results | `scripts/06-checks.sh` (EC2, EBS, S3, CloudWatch, Docker) | report with all sections | instance 2/2 checks ok; 2 volumes in-use + 1 snapshot completed; versioning Enabled; BPA 4×True; CPU datapoints; both containers healthy | PASS | `evidence/checks-*.log` |
| T8a | Crash → automatic recovery | `kill -9` the app process from the host | Docker restarts it (`restart: unless-stopped`) | restarted (RestartCount 0 → 1), healthy again after **32 s** | PASS | `evidence/t8a-crash-autorestart.log` |
| T8b | Stopped container → diagnose → recover | `docker stop` app; observe; `docker compose ps -a`, `logs`; `docker compose up -d app` | site down then restored | `/health` no response (000); `ps` showed `Exited (137)`; restored, `/health` 200 after **34 s** | PASS | `evidence/tests-*.log` (T8) |

| R8 | Cleanup checklist works | `scripts/98-cleanup-test.sh`: build throwaway stack → `99-cleanup.sh` → independent check | nothing left | 1st run: bucket left behind (CR bug in version IDs) → fixed → 2nd run: 0 VPCs, subnets, route tables, IGWs, SGs, volumes, snapshots, key pairs; bucket not found | PASS (after fix) | `evidence/98-cleanup-test.log` |
| re-run | Whole suite again after the stop/start (new IP 34.204.7.53) | `scripts/08-tests.sh` | 0 failures | 0 failures (T8a now uses `kill -9`: auto-restart confirmed) | PASS | `evidence/tests-20261218T125202Z.log` |
| re-run (HTTPS) | Whole suite after the bonus: Caddy proxy, 443 only, Elastic IP | `scripts/08-tests.sh` against `https://35-153-86-60.sslip.io` | 0 failures; T6 now: 443 allowed, 80/5432/8000 blocked | T1–T8 all PASS; T2: host listens only on :443 (and :22); T6: 443 → 200, 80 / 5432 / 8000 blocked, `iam:CreateUser` AccessDenied | PASS | `evidence/tests-20261218T132121Z.log` |

## Bonus tests (AI agent and MCP server)

Run with `scripts/12-bonus-tests.sh` on 2026-12-18 against `https://35-153-86-60.sslip.io/mcp`. Calls that need
a token run on the instance (token read from `/opt/campus-lab-hub/tokens`, never printed), but they still go
through the public HTTPS URL.

| ID | Goal | Input / steps | Expected | Actual (measured) | Result | Evidence |
|---|---|---|---|---|---|---|
| B1 | MCP rejects unauthenticated requests | `POST /mcp` with no header, an invalid bearer token, and `Basic` auth | 401 each | 401, 401, 401, with `WWW-Authenticate: Bearer realm="campus-lab-hub"` | PASS | `evidence/bonus-tests-*.log` |
| B2 | Only HTTPS is exposed; valid certificate | `GET https://<host>/health`; TCP connect to 80, 8000, 8001, 5432; read the certificate | 200; all four closed; trusted certificate | 200; 80/8000/8001/5432 closed; `CN=35-153-86-60.sslip.io`, issuer Let's Encrypt, expires 2027-03-18 | PASS | `evidence/bonus-tests-*.log`, `evidence/10-https.log` |
| B3 | Tool discovery depends on the role | `tools/list` with technician and viewer tokens | 5 vs 3 tools | technician: 5 (3 read + 2 write); viewer: only the 3 read tools | PASS | `evidence/bonus-tests-*.log` |
| B4 | Read/write separation, per-user scope | viewer calls `record_calibration`; viewer token on `POST /equipment/1/status`; `my_recent_activity` | tool error; 403; caller's identity | tool error "role 'viewer' is read-only"; HTTP 403; `you = viewer-demo` | PASS | `evidence/bonus-tests-*.log` |
| B5 | Multi-step write attributed to the caller | technician: `search_equipment` → `get_equipment_history` → `record_calibration` → history again | entry created by the token owner | created; `performed_by = technician-demo`; history grew by 1 | PASS | `evidence/bonus-tests-*.log` |
| B6 | Server-side input validation | id 0, future date, 1-character notes, `STATUS_CHANGE` type, unknown status | all rejected | all 5 rejected (`status=invalid_input` in the audit log) | PASS | `evidence/bonus-tests-*.log` |
| B7 | Audit log without secrets | read the MCP container log; search every container log for token values | one line per call; 0 tokens | lines `tool=… caller=… role=… status=… ms=…`; 0 token matches | PASS | `evidence/bonus-tests-*.log` |
| B8 | In-app agent with a real LLM | viewer token, `POST /agent/run`: "Which equipment is DUE … last entry in the history of each one?" | tools discovered from MCP; at least 2 chained calls; correct answer | Gemini `gemini-3.5-flash-lite`; discovered 3 tools at runtime; `search_equipment(DUE)` → `get_equipment_history` ×2; correct answer (OSC-002, PHM-001); 2.3 s; no changes | PASS | `evidence/agent-run-readonly.log` |
| B9 | Agent cannot write unless allowed | scripted model asks for `update_equipment_status` while "Allow changes" is off | call refused | refused: "tool … is not available in this session" (local test with a scripted model) | PASS | development test, described in the README |
| B10 | Claude custom connector | add connector (API key, Authorization: Bearer), ask "Which lab equipment is DUE?" | connects; tools listed; tool calls work | first attempts 401 (`invalid_token`: wrong clipboard content, found with the shape log); with the correct token every request 200 and `search_equipment` → `get_equipment_history` called from Anthropic's cloud | PASS | `evidence/mcp-clients-claude-gemini.log`, demo video |
| B11 | Gemini CLI (instead of Codex) | `~/.gemini/settings.json`, token from env var; `/mcp`; ask for DUE equipment | 5 tools listed; tool call works | empty variable gave 401 (`missing_token`); after reloading it, `campus_lab_hub` connected with 5 tools and `search_equipment(status: DUE)` ran after Allow once | PASS | `evidence/mcp-clients-claude-gemini.log`, demo video |

B10 and B11 were run by hand, not by the scripts. Codex was not used: it needs a paid ChatGPT plan, so Gemini CLI
was the second command-line client.

## Observations

- **`docker kill` is a manual stop.** Our first T8a attempt used `docker kill`; Docker did *not* restart the
  container, because the restart policy ignores containers stopped by the user. A real crash (the process
  dying, simulated with `kill -9` on the host PID) was restarted automatically. Both runs are kept as evidence.
- **Instance metadata hop limit.** The app container reaches S3 through the instance role only because the
  instance was launched with `HttpPutResponseHopLimit=2`; with the default of 1, `/health` would report
  `s3: degraded`.
- **Recovery timings** (32–34 s) are dominated by the health check interval (30 s), not by start-up time.

## How to re-run

```bash
bash scripts/08-tests.sh           # T1, T2, T3, T4, T6 (network + IAM), T8
bash scripts/07-snapshot-restore.sh  # T5
bash scripts/06-checks.sh          # T7
bash scripts/09-stop-start-test.sh # T3b (stops the instance for ~2 min)
bash scripts/12-bonus-tests.sh     # B1-B7 (bonus)
```
