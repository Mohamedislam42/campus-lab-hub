# Campus Lab Equipment & Calibration Hub

CSE363 Cloud Computing project. A small web application that lets a university keep track of its
laboratory equipment: where each item is, whether it is calibrated, its calibration/repair history,
and the calibration certificate files. Deployed as two Docker containers on an AWS EC2 instance in a
custom VPC, with Postgres data on a separate EBS volume and certificates in a private, versioned S3 bucket.

**Users and workflows**

| User | Workflow |
|---|---|
| Students / lab users (public) | Search equipment by asset code, lab room or status; open an item to see its status and calibration history; download its certificate through a short-lived presigned link. |
| Lab staff (staff token) | Add/edit equipment, change status, record calibrations and repairs, upload a certificate PDF/PNG/JPG (new uploads to the same log create a new S3 version). |

## Architecture

![Architecture](docs/architecture.svg)

- **VPC** `10.0.0.0/16` in `us-east-1`. **Public subnet** `10.0.1.0/24` routes `0.0.0.0/0` to the Internet
  Gateway and hosts the EC2 instance. **Private subnet** `10.0.2.0/24` has only the local route (no IGW,
  no NAT); it is reserved for internal-tier resources.
- **Security group**: inbound `80/tcp` from anywhere, `22/tcp` from the admin IP only. No rule for `5432`.
- **EC2** `t3.small`, Amazon Linux 2023, `LabInstanceProfile` (LabRole). IMDSv2 required, hop limit 2.
- **Docker Compose**: `app` (FastAPI, our Dockerfile, published `80 -> 8000`) and `db` (Postgres 16,
  port **not** published, reachable only on the `labnet` Compose network).
- **EBS** 10 GiB gp3 data volume, XFS, mounted at `/data` (fstab by UUID); Postgres files in `/data/pgdata`.
- **S3** bucket for certificates: Block Public Access on, versioning on, SSE-S3 encryption. The app uses the
  instance role (no access keys) and hands out presigned URLs that expire after 300 s.

## Repository layout

| Path | Contents |
|---|---|
| `app/` | FastAPI application (API, HTML pages, S3 storage, seed data) |
| `Dockerfile`, `.dockerignore`, `compose.yaml`, `.env.example` | Container build and stack |
| `scripts/` | AWS CLI automation, numbered in run order (see below) |
| `docs/` | Architecture diagram, IAM matrix, cost estimate, design decisions, test plan, report draft |
| `evidence/` | Command outputs captured during deployment and testing (no secrets) |

## Prerequisites

- An AWS Academy Learner Lab session (region `us-east-1`).
- On your machine: Bash (Linux/macOS, or Git Bash on Windows), OpenSSH, `curl`, AWS CLI v1 or v2.
  On Windows without the AWS CLI: `python -m venv .venv && .venv/Scripts/pip install awscli`, then
  `export AWS_CLI="$PWD/.venv/Scripts/aws"`.
- Docker Desktop only if you want to run locally (the EC2 deployment does not need it).

## Credentials

Learner Lab gives temporary keys (valid for the session, about 4 hours). In the lab page open
**AWS Details → AWS CLI: Show** and paste the block into `~/.aws/credentials` yourself. Check with
`aws sts get-caller-identity`. Never commit these keys, never put them in `.env`, and never paste them in
chat or screenshots. On EC2 nothing is needed: the instance profile supplies credentials to the app.

## Run locally

```bash
cp .env.example .env            # then replace every change-me value
docker compose up -d --build
docker compose exec app python -m app.seed
# open http://localhost/  (API docs at /docs)
```

Without Docker (development only, SQLite, no S3):

```bash
python -m venv .venv && .venv/Scripts/pip install -r requirements.txt   # bin/ on Linux/macOS
DATABASE_URL=sqlite:///./local.db STAFF_TOKEN=dev-token .venv/Scripts/python -m app.seed
DATABASE_URL=sqlite:///./local.db STAFF_TOKEN=dev-token .venv/Scripts/python -m uvicorn app.main:app --port 8000
```

## Deploy to AWS

Run from the repository root. Each script is idempotent and records the IDs it creates in `state.env`
(git-ignored), which the later scripts read.

| Step | Command | What it does |
|---|---|---|
| 1 | `bash scripts/01-network.sh` | VPC, public + private subnets, IGW, route tables, security group (SSH from your current IP) |
| 2 | `bash scripts/02-s3.sh` | Private, versioned, encrypted certificate bucket |
| 3 | `bash scripts/03-ec2.sh` | Key pair (`~/.ssh/campus-lab-hub-key.pem`), EC2 with LabInstanceProfile; `bootstrap.sh` installs Docker + Compose |
| 4 | `bash scripts/04-ebs.sh` | 10 GiB gp3 volume, attach, format XFS (only if empty), mount at `/data`, add to fstab |
| 5 | `bash scripts/05-deploy.sh` | Copy source, generate `.env` **on the instance**, `docker compose up -d --build`, seed, health check |
| 6 | `bash scripts/06-checks.sh` | Read-only status report: EC2, EBS, S3, CloudWatch, Docker (saved to `evidence/`) |
| 7 | `bash scripts/07-snapshot-restore.sh` | Snapshot `/data`, restore to a new volume, verify a marker file, delete the temporary volume |
| 8 | `bash scripts/08-tests.sh` | Automated tests T1–T4, T6 (network + IAM), T8 (saved to `evidence/`) |
| 9 | `bash scripts/09-stop-start-test.sh` | Stop/start the instance and prove the data survives (stops it for ~2 min) |
| 98 | `bash scripts/98-cleanup-test.sh` | Tests the cleanup script on a separate throwaway stack (real stack untouched) |
| 99 | `CONFIRM=yes bash scripts/99-cleanup.sh` | Delete everything above, in dependency order |

The app is then at `http://<PUBLIC_IP>/` (`PUBLIC_IP` is in `state.env`).

**Staff token.** It is generated on the instance and never leaves it. To use the Staff page:
`ssh -i ~/.ssh/campus-lab-hub-key.pem ec2-user@<PUBLIC_IP> "grep STAFF_TOKEN /opt/campus-lab-hub/.env"`

**After a lab session restarts** the instance is stopped and gets a new public IP. Start it
(`aws ec2 start-instances --instance-ids <INSTANCE_ID>`), then re-run `bash scripts/03-ec2.sh` to record
the new IP. `/data` is remounted from fstab and both containers restart (`restart: unless-stopped`).
If your own IP changed, update the SSH rule (re-create it with the new `/32`).

## Testing

The test plan and results (T1–T8) are in [docs/test-results.md](docs/test-results.md); the raw outputs are
in `evidence/`. Quick checks:

```bash
curl http://<PUBLIC_IP>/health                       # {"status":"ok","db":"ok","s3":"ok"}
bash scripts/06-checks.sh                             # full status report
```

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `Unable to locate credentials` / `ExpiredToken` | Learner Lab keys expired. Copy fresh ones from AWS Details into `~/.aws/credentials`. |
| `/health` says `"s3":"degraded"` | `S3_BUCKET` missing in `/opt/campus-lab-hub/.env`, or the container cannot reach instance metadata: the instance needs `HttpPutResponseHopLimit=2` (set by `03-ec2.sh`). |
| SSH times out | Your public IP changed; the security group only allows the IP recorded as `ADMIN_CIDR`. |
| App container `unhealthy` / restarting | `docker compose logs app`; usually the database is not ready or `.env` is wrong. `docker compose up -d` after fixing. |
| `db` will not start after a restore or move | Postgres keeps the password it was initialised with in `/data/pgdata`; keep the original `.env`. |
| On Windows Git Bash, AWS rejects `/dev/...` arguments | `lib.sh` sets `MSYS_NO_PATHCONV=1`; run the scripts through it, not by hand. |
| `upload` returns 503 | S3 unavailable or bucket wrong; check `docker compose logs app` and `aws s3api head-bucket`. |

## Teardown

```bash
CONFIRM=yes bash scripts/99-cleanup.sh
```

Then confirm in the console that no instances, volumes, snapshots, Elastic IPs or the bucket remain.
See [docs/cost-estimate.md](docs/cost-estimate.md) for the cleanup checklist and hidden-cost notes.

## Team

| Member | ID | Lead area | Core responsibilities |
|---|---|---|---|
| Mohamed Islam Mohamed | 22101341 | Solution Architect / Researcher | Problem framing, trade-offs, architecture diagram, integration review |
| Omar Tamer Abdullah | 23101428 | Compute & Networking | EC2 bootstrap, VPC, subnets, routes, IGW, security groups |
| Ibrahim Mohamed Anwar | 23101346 | Identity & Storage | LabRole matrix, EBS persistence and snapshot recovery, S3 versioning and presigned URLs |
| Moaz Mahmoud Gaber | 23101486 | Docker & Deployment | Dockerfile, Compose, internal network, health check, restart policy, image improvements |
| Ahmed Ibrahim Mohamed | 21100777 | Security, Validation & Demo Ops | Boundary tests, backup validation, demo runbook, QA and release checklist |
| Yassin Nader Ahmed | 23101504 | Testing & Documentation | Test cases T1–T8, README, report, contribution log, AI-assistance declaration |
| Ziad Mohamed Farouk | 20200103 | Automation & Cost | AWS CLI scripts, operational checks, failure/recovery test, cost table, cleanup |

Contribution log: [docs/contribution-log.md](docs/contribution-log.md).
