# Engineering decisions (Section 6)

Evidence labels: **[measured]** = we ran it and recorded the output (file in `evidence/`);
**[estimated]** = calculated from published prices or documentation; **[opinion]** = team judgement.

---

## Decision 1 — Where should certificates and database data be stored? (EBS vs S3)

**Decision question.** Where should we keep (a) the equipment and calibration records and (b) the uploaded
calibration certificate files?

**Alternatives.**
1. Everything on the EBS data volume: Postgres files and certificate files in `/data`.
2. Everything in S3: export records as JSON objects and store certificates as objects.
3. **Split: Postgres on EBS, certificates in S3** (chosen).

**Criteria.** Access pattern, durability, sharing with users, versioning/history, cost, effort.

**Sources.**
- AWS, *Amazon EBS volumes* and *Amazon EBS snapshots* — EBS is block storage attached to one instance in
  one Availability Zone; snapshots are stored in S3 and are incremental.
  https://docs.aws.amazon.com/ebs/latest/userguide/ebs-volumes.html
- AWS, *Sharing objects with presigned URLs* — time-limited access to private objects.
  https://docs.aws.amazon.com/AmazonS3/latest/userguide/using-presigned-url.html
- AWS, *Using versioning in S3 buckets*. https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html

**Evidence.**
- Postgres needs a POSIX file system with low-latency random reads/writes and fsync; it cannot run on an
  object store. [documentation / opinion]
- A certificate is written once, read occasionally, and must be shareable with a user who has no server
  account: a presigned URL gives a 300-second link straight from S3 without streaming through our app.
  [measured: T4 in `evidence/`]
- Re-uploading a certificate created a new S3 version and the older version stayed downloadable. [measured: T4]
- Storage price: gp3 ≈ $0.08/GiB-month (provisioned, paid even when empty) vs S3 Standard ≈ $0.023/GiB-month
  (paid for what is stored). [estimated]

**Choice and justification.** Option 3. Structured, frequently-updated records go to Postgres on EBS
(fast block storage, survives container recreation and instance stop/start, snapshot-able). Files go to S3
because it gives versioning, 11-nines durability, pay-per-use pricing and safe sharing via presigned URLs,
none of which EBS offers. The split also keeps large binary files out of the database and its backups.

**Limitations.** EBS is tied to one AZ and one instance; if we needed several app instances we would move
the database to a managed service (RDS) rather than share an EBS volume. If certificates were tiny and never
shared, storing them in Postgres would be simpler.

---

## Decision 2 — How should the image be built? (base image and build design)

**Decision question.** Which base image and Dockerfile structure should the application image use?

**Alternatives.**
1. Single stage on the full `python:3.12` image, running as root (the typical first attempt).
2. **Multi-stage: dependencies built in a `builder` stage, copied into `python:3.12-slim`, run as a non-root
   user** (chosen).
3. `python:3.12-alpine` (musl libc).

**Criteria.** Image size, attack surface, build/rebuild time, compatibility of Python wheels, maintainability.

**Sources.**
- Docker, *Building best practices* (multi-stage builds, minimal base images, `USER`, ordering for cache).
  https://docs.docker.com/build/building/best-practices/
- Docker, *Multi-stage builds*. https://docs.docker.com/build/building/multi-stage/

**Evidence** (full method in `evidence/docker-image-comparison.md`).

| | Option 1 | Option 2 (ours) |
|---|---|---|
| Image size | 1.82 GB [measured] | 336 MB, **81.5 % smaller** [measured] |
| Runtime user | root [measured] | `appuser` UID 10001 [measured] |
| Rebuild after a code-only change | — | 3 s, dependency layer cached [measured] |
| Cold build | 349 s [measured, includes download] | 158 s [measured, includes download] |

- Alpine uses musl; `psycopg[binary]` and other wheels are built for glibc, which can force source builds
  and slow or break installs. [documentation / opinion]

**Choice and justification.** Option 2. A smaller image pulls faster onto EC2 and contains fewer packages
that could have vulnerabilities; running as non-root limits what an attacker could do after an exploit in
the app; copying `requirements.txt` before the code makes everyday rebuilds take seconds.

**Limitations.** The slim image lacks debugging tools (we install only `curl` for the health check). If we
needed compiled dependencies at runtime, or a distroless image for an even smaller surface, the trade-offs
would change.

---

## Decision 3 — Public vs private placement, and what the private subnet adds without a NAT Gateway

**Decision question.** Where should the application and the database run, and how do we keep the database
unreachable from the internet?

**Alternatives.**
1. **One EC2 instance in the public subnet running both containers; database port not published and no
   security-group rule for it; private subnet created and reserved** (chosen).
2. App instance in the public subnet and a second database instance in the private subnet (no public IP),
   reachable only from the app security group.
3. App instance in the private subnet behind a load balancer, with a NAT Gateway for outbound updates.

**Criteria.** Reachability, attack surface, routing complexity, cost, effort within Learner Lab.

**Sources.**
- AWS, *Subnets for your VPC* — a subnet is public only if its route table routes to an Internet Gateway.
  https://docs.aws.amazon.com/vpc/latest/userguide/configure-subnets.html
- AWS, *NAT gateways* — pricing per hour and per GB processed.
  https://docs.aws.amazon.com/vpc/latest/userguide/vpc-nat-gateway.html
- Docker, *Networking in Compose* — services reach each other by name on the project network; only
  `ports:` are published to the host. https://docs.docker.com/compose/how-tos/networking/

**Evidence.**
- From the internet, a TCP connection to port 5432 on the instance's public IP timed out. [measured: T6]
- SSH from a network outside the admin `/32` timed out; from the admin IP it succeeded. [measured: T6]
- Inside the instance, `ss -ltn` shows no host listener on 5432; the app reaches `db:5432` over `labnet`.
  [measured: T6 / T2]
- A NAT Gateway would cost ≈ $0.045/h ≈ $33/month before data charges — more than the whole rest of the
  stack. [estimated]
- An instance in a private subnet with no NAT could not run `dnf install` or `docker pull`; it would need a
  pre-built AMI or images shipped via S3 and a VPC endpoint. [documentation]

**Choice and justification.** Option 1. The database is protected twice: Docker never publishes 5432 to the
host, and the security group has no rule for it, so there is no path from the internet even if one layer
were misconfigured. It costs nothing extra and fits the 4-hour lab sessions. The private subnet is still
created with a route table that has **only** the local route: it documents where an internal tier would go
and proves the routing difference.

**Limitations.** App and database share one instance, so they share its failure (no high availability)
and its CPU/memory. With a larger budget, or for real users, we would choose option 2 (or RDS in private
subnets) and put an HTTPS load balancer in front.
