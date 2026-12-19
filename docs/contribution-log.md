# Individual contribution log


| Member | ID | Lead area |
|---|---|---|
| Mohamed Islam Mohamed | 22101341 | Solution Architect / Researcher |
| Omar Tamer Abdullah | 23101428 | Compute & Networking |
| Ibrahim Mohamed Anwar | 23101346 | Identity & Storage |
| Moaz Mahmoud Gaber | 23101486 | Docker & Deployment |
| Ziad Mohamed Farouk | 20200103 | Automation & Cost |
| Yassin Nader Ahmed | 23101504 | Testing & Documentation |
| Ahmed Ibrahim Mohamed | 21100777 | Security, Validation & Demo Ops |

## Log

| Member | Task | Evidence |
|---|---|---|
| Mohamed Islam Mohamed | Milestone A proposal: problem, users, workflows, initial diagram | proposal file |
| Mohamed Islam Mohamed | Architecture diagram; design decisions 1–3 and sources | `docs/architecture.svg`, `docs/design-decisions.md` |
| Omar Tamer Abdullah | VPC, subnets, route tables, IGW, security group | `scripts/01-network.sh`, `evidence/01-network.log` |
| Omar Tamer Abdullah | EC2 launch and bootstrap | `scripts/03-ec2.sh`, `scripts/bootstrap.sh`, `evidence/03-ec2.log` |
| Ibrahim Mohamed Anwar | IAM matrix on LabRole; allow/deny test | `docs/iam-matrix.md`, T6 in `evidence/tests-*.log` |
| Ibrahim Mohamed Anwar | S3 bucket, versioning, presigned access (T4) | `scripts/02-s3.sh`, `evidence/02-s3.log` |
| Ibrahim Mohamed Anwar | EBS data volume, /data mount, snapshot and restore (T5) | `scripts/04-ebs.sh`, `scripts/07-snapshot-restore.sh`, `evidence/07-snapshot-restore.log` |
| Moaz Mahmoud Gaber | Dockerfile (multi-stage, non-root), Compose, health checks | `Dockerfile`, `compose.yaml` |
| Moaz Mahmoud Gaber | Image measurement and deployment | `evidence/docker-image-comparison.md`, `scripts/05-deploy.sh` |
| Ziad Mohamed Farouk | AWS CLI scripts and status checks (T7) | `scripts/`, `evidence/checks-*.log` |
| Ziad Mohamed Farouk | Failure/recovery test (T8), cost table, cleanup | `evidence/t8a-crash-autorestart.log`, `docs/cost-estimate.md`, `scripts/99-cleanup.sh` |
| Yassin Nader Ahmed | Test cases T1–T8, README, report, this log, AI declaration | `docs/test-results.md`, `README.md`, `docs/report.md` |
| Ahmed Ibrahim Mohamed | Network boundary tests incl. SSH from unauthorised network | T6 in `docs/test-results.md` |
| Ahmed Ibrahim Mohamed | Backup validation and demo operations | `evidence/07-snapshot-restore.log`, `docs/test-results.md` (T5) |
| _(assign)_ | Bonus: HTTPS reverse proxy, Elastic IP, security group 443 | `Caddyfile`, `scripts/10-https.sh`, `evidence/10-https.log` |
| _(assign)_ | Bonus: MCP server, per-user tokens, bonus tests | `mcpserver/server.py`, `app/auth.py`, `scripts/11-tokens.sh`, `scripts/12-bonus-tests.sh` |
| _(assign)_ | Bonus: in-app AI agent (Gemini), architecture diagram, demo video | `app/agent.py`, `docs/bonus-architecture.svg`, `evidence/agent-run-readonly.log` |
