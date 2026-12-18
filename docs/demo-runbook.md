# Demo runbook (12–15 minutes) and release checklist

## Before the slot (30 min earlier)

1. Start the Learner Lab; copy fresh keys into `~/.aws/credentials` (do **not** show them on screen).
2. Start the instance and refresh its IP:
   `aws ec2 start-instances --instance-ids <INSTANCE_ID>` then `bash scripts/03-ec2.sh`
   (re-runs safely; records the new `PUBLIC_IP`).
3. If your own IP changed, the SSH rule must be updated (see README → Troubleshooting).
4. `bash scripts/06-checks.sh` → both containers healthy, `/health` = ok.
5. Open `http://<PUBLIC_IP>/` in the browser; open the AWS console tabs: EC2 instance, VPC route tables,
   security group, Volumes/Snapshots, S3 bucket (Versions toggle on).
6. Read the staff token on the instance only when needed and paste it without showing it:
   `ssh -i ~/.ssh/campus-lab-hub-key.pem ec2-user@<PUBLIC_IP> "grep STAFF_TOKEN /opt/campus-lab-hub/.env"`
7. Presigned URLs expire after 300 s: generate them live, not beforehand.

## Running order

| Min | Who | Show | Evidence it proves |
|---|---|---|---|
| 0–2 | Mohamed Islam | Problem, users, architecture diagram | — |
| 2–4 | Yassin | Live workflow: search → item → staff records calibration with a PDF → viewer sees it | T1 |
| 4–6 | Omar | VPC, two route tables (private has no IGW route), SG rules; `curl` to :5432 times out | R2, T6 |
| 6–8 | Ibrahim | Re-upload certificate → two versions in S3 console; presigned link works, plain URL 403; `aws iam create-user` AccessDenied on the instance | T4, R3, T6 |
| 8–10 | Moaz | `docker compose ps`, health, logs; `--force-recreate`, record still there; image 1.82 GB → 336 MB | T2, T3, R6 |
| 10–12 | Ziad | `06-checks.sh` output; kill -9 app process → auto restart; stop → diagnose → recover; cost table | T7, T8, R8 |
| 12–14 | Ahmed | Snapshot restore result; SSH from hotspot blocked; cleanup checklist | T5, T6, R8 |
| 14–15 | All | Limitations and questions | — |

## Release checklist (before submission)

- [ ] `git status` clean; `git log` shows the history; repository shared with the teaching team.
- [ ] `git grep -nE "AKIA|ASIA|aws_secret|aws_session_token|BEGIN .*PRIVATE KEY"` returns nothing.
- [ ] `.env`, `state.env`, `*.pem` are not tracked (`git ls-files | grep -E "\.env$|state\.env|\.pem"` empty).
- [ ] README steps re-read against what was deployed.
- [ ] `docs/test-results.md` has date, expected, actual, pass/fail and evidence for every test.
- [ ] Report, contribution log and AI declaration edited by the team.
- [ ] After grading: `CONFIRM=yes bash scripts/99-cleanup.sh` and console check.
