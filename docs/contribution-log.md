# Individual contribution log

Required by Section 3 of the brief: member, task, date, commit/evidence. **Each member must fill in their
own rows** with what they actually did (and link the commit or evidence file). The "Lead area" rows are the
agreed responsibilities; the task rows below them are a starting template from the work in this repository.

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

| Date | Member | Task | Evidence / commit |
|---|---|---|---|
| _Week 11_ | Mohamed Islam Mohamed | Milestone A proposal: problem, users, workflows, initial diagram | _proposal file / commit_ |
| _date_ | Mohamed Islam Mohamed | Architecture diagram; design decisions 1–3 and sources | `docs/architecture.svg`, `docs/design-decisions.md` |
| _date_ | Omar Tamer Abdullah | VPC, subnets, route tables, IGW, security group | `scripts/01-network.sh`, `evidence/01-network.log` |
| _date_ | Omar Tamer Abdullah | EC2 launch and bootstrap | `scripts/03-ec2.sh`, `scripts/bootstrap.sh`, `evidence/03-ec2.log` |
| _date_ | Ibrahim Mohamed Anwar | IAM matrix on LabRole; allow/deny test | `docs/iam-matrix.md`, T6 in `evidence/tests-*.log` |
| _date_ | Ibrahim Mohamed Anwar | S3 bucket, versioning, presigned access (T4) | `scripts/02-s3.sh`, `evidence/02-s3.log` |
| _date_ | Ibrahim Mohamed Anwar | EBS data volume, /data mount, snapshot and restore (T5) | `scripts/04-ebs.sh`, `scripts/07-snapshot-restore.sh`, `evidence/07-snapshot-restore.log` |
| _date_ | Moaz Mahmoud Gaber | Dockerfile (multi-stage, non-root), Compose, health checks | `Dockerfile`, `compose.yaml` |
| _date_ | Moaz Mahmoud Gaber | Image measurement and deployment | `evidence/docker-image-comparison.md`, `scripts/05-deploy.sh` |
| _date_ | Ziad Mohamed Farouk | AWS CLI scripts and status checks (T7) | `scripts/`, `evidence/checks-*.log` |
| _date_ | Ziad Mohamed Farouk | Failure/recovery test (T8), cost table, cleanup | `evidence/t8a-crash-autorestart.log`, `docs/cost-estimate.md`, `scripts/99-cleanup.sh` |
| _date_ | Yassin Nader Ahmed | Test cases T1–T8, README, report, this log, AI declaration | `docs/test-results.md`, `README.md`, `docs/report.md` |
| _date_ | Ahmed Ibrahim Mohamed | Network boundary tests incl. SSH from unauthorised network | T6 in `docs/test-results.md` |
| _date_ | Ahmed Ibrahim Mohamed | Backup validation, demo runbook, release checklist | `docs/demo-runbook.md` |
