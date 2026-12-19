# Milestone B — Technical checkpoint (Week 13)

Campus Lab Equipment & Calibration Hub · CSE363 · team of 7 (see `docs/contribution-log.md`)

The brief asks us to present four things. This note lists each one and where its evidence is in this package.

## 1. A working local multi-container system

`compose.yaml` runs the stack with Docker Compose on a laptop. Tested on Docker Desktop 29.10.2 for Windows on
2026-12-18: all 4 containers healthy; `https://localhost/` 200; `/health` gives db ok (S3 "degraded" is expected
locally, because there is no instance role); MCP without a token gives 401.

| Service | Image | Role | Published port |
|---|---|---|---|
| `db` | `postgres:16` | Database; data in `./data/pgdata` | none (internal only) |
| `app` | built from our `Dockerfile` | FastAPI web app + REST API | none (behind the proxy) |
| `proxy` | `caddy:2.10-alpine` | HTTPS reverse proxy (local certificate on `localhost`) | 443 |
| `mcp` | same image as `app` | MCP server (bonus) | none |

```bash
cp .env.example .env          # replace every change-me value; keep TLS_ISSUER=internal
docker compose up -d --build
docker compose exec app python -m app.seed
docker compose ps             # all services Up / healthy
# open https://localhost/  (accept the local certificate warning)
```

The core of the checkpoint is two services (`app` + `db`) talking over the private network `labnet`. The
other two were added later for the bonus.

## 2. Dockerfile and Compose file

- `Dockerfile`: multi-stage build on `python:3.12-slim`, runs as the non-root `appuser` (UID 10001). The image
  is 336 MB, against 1.82 GB for a single-stage baseline (`evidence/docker-image-comparison.md`).
- `compose.yaml`: health checks, `depends_on: service_healthy`, `restart: unless-stopped`, and no database port
  published.
- `.dockerignore`, `.env.example`, `requirements.txt`.

## 3. Evidence of EC2 / VPC setup

| What | Evidence |
|---|---|
| VPC 10.0.0.0/16, public 10.0.1.0/24 and private 10.0.2.0/24 subnets, IGW, route tables, security group | `evidence/01-network.log`, `scripts/01-network.sh` |
| S3 bucket: private, versioned, encrypted | `evidence/02-s3.log` |
| EC2 `t3.small`, Amazon Linux 2023, `LabInstanceProfile`, IMDSv2 | `evidence/03-ec2.log`, `scripts/03-ec2.sh` |
| EBS data volume mounted at `/data` | `evidence/04-ebs.log` |
| Status report (EC2, EBS, S3, CloudWatch, Docker) | `evidence/checks-*.log` |

## 4. Vertical slice: a request reaches the app and data is created and retrieved

Test T1 (`evidence/tests-*.log`, `docs/test-results.md`):
1. `GET /` → 200, and searching for `OSC-002` returns the instrument (read path: browser → app → Postgres).
2. Staff `POST /equipment/2/logs` with a calibration and a PDF certificate → **201** (write path: app → Postgres
   and S3).
3. Viewer `GET /equipment/2` shows the new entry (data retrieved).
4. The same POST without the staff token → **401**.

Live demo: open the site, search for OSC-002, add a calibration on its page (Staff token), then reload and see it.

## 5. Remaining access restrictions and technical risks

| Restriction or risk | Impact | Mitigation |
|---|---|---|
| Learner Lab cannot create IAM roles or users | No least-privilege custom role | Use `LabInstanceProfile`; document the policy we would use (`docs/iam-matrix.md`) |
| Lab keys expire after 4 h; instances stop when the session ends | Scripts fail mid-run; site offline between sessions | `check_aws` fails fast; containers and `/data` come back on start (tested: T3b) |
| Public IP changes after stop/start | Bookmarked URLs break | Re-run `03-ec2.sh` (or an Elastic IP, if approved) |
| Single instance, single AZ | No high availability | Accepted for the lab; EBS snapshots for recovery (T5) |
| Windows tooling (Git Bash path conversion, CRLF) | AWS CLI arguments and SSH keys broke | Fixed in `scripts/lib.sh` (`MSYS_NO_PATHCONV`, `tr -d '\r'`) |
| Learner Lab credit | Running resources cost money | Cost estimate and tested cleanup script (`docs/cost-estimate.md`) |
