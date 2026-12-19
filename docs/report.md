# Campus Lab Equipment & Calibration Hub — Technical Report

CSE363 Cloud Computing · Alamein International University · Team of 7 (see Appendix A)



---

## 1. Introduction

**Problem.** University laboratories hold expensive instruments (oscilloscopes, balances, centrifuges,
spectrophotometers) that must be calibrated on schedule. Today the status of an instrument and its last
calibration certificate are kept on paper or in scattered spreadsheets, so students cannot tell whether an
instrument is safe to use, and staff lose certificates that auditors ask for.

**Users.** (1) Students and lab users, who only need to look things up; (2) lab staff and technicians, who
record calibrations, repairs and status changes and upload certificates.

**Scope (MVP).** Two workflows that create and later retrieve persistent data:
1. *Staff record a calibration*: choose an instrument, enter date, technician and notes, attach the
   certificate (PDF/PNG/JPG ≤ 10 MB). Re-uploading a corrected certificate keeps the old one as a version.
2. *A user checks an instrument*: search by asset code, room or status, open the item, see its history and
   download the certificate through a link that expires after five minutes.

**Functional requirements.** Search and detail pages without login; staff endpoints protected by a token
(`X-Staff-Token`, 401 otherwise); server-side validation of inputs and file type (magic bytes); health
endpoint that distinguishes a database failure (503) from an S3 problem (degraded, 200).

## 2. Architecture

![Architecture](architecture.svg)

**Data flow.** The browser reaches the instance over HTTPS on port 443 (`https://35-153-86-60.sslip.io`, an
Elastic IP with a free sslip.io hostname) through the Internet Gateway. A Caddy reverse proxy container is
the only published port. It terminates TLS with a Let's Encrypt certificate and forwards requests to the `app`
container (port 8000) over `labnet`. (Until the bonus work the app was published directly on port 80; the
first test runs in §5 used that setup.) The app queries Postgres in the `db`
container by service name over the private Compose network `labnet`; Postgres stores its files on the EBS
volume mounted at `/data`. When staff upload a certificate, the app writes it to S3 using temporary
credentials of `LabRole` obtained from the instance metadata service; when a user downloads, the app returns
a presigned URL and the browser fetches the object **directly from S3**.

**AWS services.** EC2 (compute), VPC (isolation and routing), IAM instance profile (identity), EBS (block
storage for the database), S3 (object storage for certificates), CloudWatch (basic metrics), AWS CLI
(automation).

**Network and security rationale.**

| Element | Setting | Reason |
|---|---|---|
| VPC | 10.0.0.0/16 | Room for many /24 subnets; no overlap with Docker's 172.17–172.18 ranges |
| Public subnet | 10.0.1.0/24, route 0.0.0.0/0 → IGW | Hosts the only instance that must be reachable |
| Private subnet | 10.0.2.0/24, local route only | Placement for an internal tier; provably has no internet path |
| Security group | 443 from 0.0.0.0/0; 22 from admin /32; 80 closed | Users need HTTPS only; only the operator needs SSH |
| Reverse proxy | Caddy, only container with a published port (443) | One TLS entry point; app, MCP and DB ports stay internal |
| Database | port not published, no SG rule | Two independent layers keep it off the internet |
| IMDSv2 | required, hop limit 2 | Token-based metadata; container can reach role credentials |
| S3 | Block Public Access ×4, SSE-S3, presigned 300 s | Objects never public; time-limited sharing |

## 3. Implementation

All infrastructure was created with the AWS CLI scripts in `scripts/` (numbered in run order). Each script
is idempotent, records resource IDs in `state.env` (git-ignored) and fails early with a clear message if
credentials have expired. Outputs are saved in `evidence/`.

**EC2 (R1).** `t3.small` (2 vCPU, 2 GiB) — `t3.micro` (1 GiB) is tight for building the image and running
Postgres together. AMI: latest Amazon Linux 2023 x86_64 (`ami-0fa88d83e006b22c6` at deployment),
chosen for long-term support, `dnf` packages and the pre-installed AWS CLI. Region us-east-1, AZ
us-east-1a. User data (`scripts/bootstrap.sh`) installs Docker, the Compose and Buildx plugins, and adds
`ec2-user` to the `docker` group.

**VPC (R2).** `scripts/01-network.sh` creates the VPC, both subnets, two route tables and the IGW
(evidence: `evidence/01-network.log`, which lists both route tables: the private one only has
`10.0.0.0/16 → local`). Boundary tests are in §5.

**IAM (R3).** Learner Lab forbids creating roles, so the instance uses `LabInstanceProfile`. The permission
matrix, the analysis of `LabRole`'s policies, the reasons for roles over keys, and the least-privilege policy
we would use in a normal account are in `docs/iam-matrix.md`. Allowed and denied actions were both tested.

**EBS (R4).** `scripts/04-ebs.sh` creates a 10 GiB gp3 volume in the instance's AZ, attaches it as
`/dev/sdf` (visible as `/dev/nvme1n1`), formats it XFS **only if it has no file system**, and mounts it at
`/data` through `/etc/fstab` by UUID with `nofail`. Compose bind-mounts `/data/pgdata` into Postgres.
*Container storage vs Docker volumes vs EBS:* a container's writable layer disappears when the container is
removed; a Docker volume survives container removal but lives on the instance's root disk; an EBS volume
is a separate network block device that survives container removal, instance stop/start and even instance
termination, can be moved to another instance, and can be snapshotted.

**S3 (R5).** `scripts/02-s3.sh` creates the bucket with all four Block Public Access settings, versioning
and default encryption. Object keys are `certificates/<asset>/<uuid>_<file>`. Replacing a certificate
writes to the same key, so S3 keeps the previous version and the UI can list and download old versions.

**Docker (R6).** Student-authored multi-stage `Dockerfile` on `python:3.12-slim`, `.dockerignore`,
`compose.yaml` with two services, `labnet` bridge network, `.env.example`, `restart: unless-stopped`,
health checks for both services, and `depends_on: condition: service_healthy` so the app starts only after
Postgres is ready. Two quality improvements with measurements are in §4 (Decision 2).

**AWS CLI (R7).** More than three operations across EC2, EBS, S3, IAM/STS and CloudWatch, e.g.
`ec2 describe-instances`, `ec2 create-snapshot`, `s3api list-object-versions`,
`cloudwatch get-metric-statistics`. Reusable script: `scripts/06-checks.sh` (read-only status report).
*Advantage of the CLI:* repeatable, scriptable and reviewable — the whole environment was rebuilt from
the same commands. *Limitation:* no visual overview and easy to make silent mistakes (for example, Git Bash
on Windows rewrote `/dev/xvda` into a Windows path until we disabled path conversion), and Learner Lab
keys expire after four hours.

**Operations (R8).** Metrics: EC2 status checks, CloudWatch CPU (available in our lab), `docker stats`,
health checks and logs (`evidence/checks-*.log`). Failure scenarios and recovery: §5. Cost and cleanup:
`docs/cost-estimate.md`.

## 4. Research and trade-offs

Three decisions, each with alternatives, criteria, sources, labelled evidence and limitations, are in
`docs/design-decisions.md`:

1. **EBS vs S3** — Postgres on EBS, certificates in S3 (presigned sharing and versioning only S3 provides).
2. **Base image and build design** — multi-stage + slim + non-root: **1.82 GB → 336 MB (−81.5 %)**,
   runs as UID 10001, 3 s rebuild for code-only changes [measured].
3. **Public vs private placement** — single instance in the public subnet, database protected by two layers;
   private subnet kept without a NAT Gateway (≈ $33/month estimated) because nothing there needs internet.

## 5. Verification and recovery

Full table: `docs/test-results.md`. Summary (all run on 2026-12-18; the whole suite was re-run with 0 failures
after the move to HTTPS):

| Test | Result | Key measurement |
|---|---|---|
| T1 Reachability | PASS | staff POST 201, viewer sees the log; no token → 401 |
| T2 Container cooperation | PASS | both healthy; app → `db` over `labnet`; no host listener on 5432 |
| T3 Persistence | PASS | data present after `--force-recreate`; also after EC2 stop/start |
| T4 Storage protection | PASS | 2 versions; presigned 200/200; unsigned URL 403 |
| T5 Recovery | PASS | snapshot in 62 s; restored marker identical |
| T6 Security | PASS | 443 allowed (80 in the first run); 80, 5432, 8000 and SSH from a hotspot blocked; `iam:CreateUser` denied |
| T7 Automation | PASS | `06-checks.sh` covers EC2, EBS, S3, CloudWatch, Docker |
| T8 Operational failure | PASS | crash auto-restarted (32 s); stopped container diagnosed and restored (34 s) |

**Incident worth reporting.** `docker kill` did not trigger the restart policy — Docker treats it as a
manual stop. Killing the process itself (a real crash) did. This changed how we describe our resilience:
the restart policy covers crashes, not operator mistakes.

**Limitations.** Single instance and single AZ (no high availability). The web UI still uses one shared staff
token: per-user bearer tokens exist for the API, MCP and agent, but there are no user accounts or login
pages. The sslip.io hostname depends on the Elastic IP, which needs teaching-team approval. `LabRole` is
broader than least privilege.

## 6. Cost, reflection and conclusion

**Cost.** ≈ $4.56/month for lab-style use (80 h) and ≈ $21.33/month always-on, in us-east-1 (estimates;
details, hidden charges and the tested cleanup checklist in `docs/cost-estimate.md`). EBS and snapshots are
billed even when the instance is stopped. NAT Gateways were deliberately avoided. The bonus Elastic IP is
also billed while the instance is stopped, raising lab-style use to ≈ $7.81/month. The Gemini API free tier
costs nothing.

**Lessons learned.** why the hop limit matters for containers using
instance roles; that a health check interval dominates recovery time; scripting made rebuilding the lab
after each 4-hour session fast.

**Future improvements.** A proper domain instead of sslip.io; per-user accounts and login for the web UI; an S3
lifecycle rule to expire old non-current versions; scheduled snapshots (Data Lifecycle Manager); database on
a second instance in the private subnet or RDS; CloudWatch alarms.

## 7. Bonus: AI agent and MCP server

Full instructions, the tool list and the security table are in the README ("Bonus: AI agent and MCP
server"). The diagram is `docs/bonus-architecture.svg`, and the test results are B1–B9 in `docs/test-results.md`.

- **MCP server** (`mcpserver/server.py`, Python MCP SDK, Streamable HTTP at `https://<host>/mcp`). It has 5 tools
  with typed schemas: 3 read (`search_equipment`, `get_equipment_history`, `my_recent_activity`) and 2 write
  (`record_calibration`, `update_equipment_status`). It calls the app's REST API with the caller's token and
  has no database access.
- **Authentication and scoping.** Every request needs `Authorization: Bearer <token>`; otherwise it gets 401.
  Tokens are per person and stored as SHA-256 hashes. A `viewer` sees only read tools; a `technician` can also
  write. Writes are recorded under the token's owner, and the app re-checks every rule (403).
- **Agent** (`app/agent.py`). A Gemini (`gemini-3.5-flash-lite`, free tier) tool-calling loop. It lists the tools
  from the MCP server at runtime, with the user's own token, and runs up to 8 steps. Tool results are passed
  back as untrusted data, and write tools are offered only when the user allows changes. Measured: a
  3-call read task completed in 2.3 s.
- **Portability.** The same URL and tokens are used by the Claude custom connector and by Gemini CLI
  (`~/.gemini/settings.json`), as shown in the demo video. Gemini CLI replaced Codex, which needs a paid
  ChatGPT plan that the team does not have.

## Appendices

- **A. Contribution log** — `docs/contribution-log.md`
- **B. Commands and scripts** — `scripts/`, `README.md`
- **C. Evidence** — `evidence/`
- **D. References** — AWS EC2 IAM roles; EBS volumes and snapshot restore; S3 presigned URLs, versioning
  and Block Public Access; VPC subnets and NAT gateways; Docker build best practices, multi-stage builds,
  Compose networking (URLs in `docs/design-decisions.md` and the project brief).
