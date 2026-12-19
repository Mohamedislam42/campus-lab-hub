# Cost estimate and cleanup checklist (R8)

**Region:** us-east-1 (N. Virginia), Linux on-demand.
**Status of figures:** all unit prices are **estimates** from the public AWS price list as we understood it
in December 2026.

## Assumptions

- One `t3.small` instance running only during lab sessions: **4 h/day × 20 days = 80 h/month** (a
  "always on" column is shown for comparison).
- Root volume 20 GiB gp3 + data volume 10 GiB gp3 (gp3 baseline 3000 IOPS / 125 MB/s, no extra).
- One snapshot of the data volume kept; incremental size ≈ data written ≈ 1 GiB.
- S3: < 1 GiB of certificates incl. old versions, a few thousand requests.
- Core project: one public IPv4 address while the instance runs. No NAT Gateway, no load balancer.
- Bonus (since 2026-12-18): that address is an **Elastic IP**, so the HTTPS name stays the same between lab
  sessions. It costs the same $0.005/h while attached, but it is also billed while the instance is stopped.
  The bonus guide allows an Elastic IP **only if the teaching team approves it**. Without approval, release
  it (`aws ec2 release-address --allocation-id <EIP_ALLOC_ID>`) and re-run `05-deploy.sh` after each restart.
- Bonus: the AI agent uses the Gemini API **free tier** ($0, rate-limited). Caddy and the MCP server run on the
  same instance, so they add no AWS cost.
- Data transfer out < 100 GB/month (inside the AWS free monthly allowance).

## Estimated monthly cost

| Item | Unit price (estimate) | Lab usage (80 h) | Always on (730 h) |
|---|---|---|---|
| EC2 `t3.small` | $0.0208 / hour | $1.66 | $15.18 |
| Public IPv4 address (in use) | $0.005 / hour | $0.40 | $3.65 |
| EBS gp3 root 20 GiB | $0.08 / GiB-month | $1.60 | $1.60 |
| EBS gp3 data 10 GiB | $0.08 / GiB-month | $0.80 | $0.80 |
| EBS snapshot ~1 GiB | $0.05 / GiB-month | $0.05 | $0.05 |
| S3 Standard ~1 GiB + requests | $0.023 / GiB-month + ~$0.005 / 1k PUT | ~$0.05 | ~$0.05 |
| Data transfer out | first 100 GB/month free | $0.00 | $0.00 |
| **Total (core)** | | **≈ $4.56 / month** | **≈ $21.33 / month** |
| Bonus: Elastic IP also billed while stopped (730 h instead of 80 h) | $0.005 / hour | +$3.25 | +$0.00 |
| Bonus: Gemini API (free tier) | $0 | $0.00 | $0.00 |
| **Total with bonus** | | **≈ $7.81 / month** | **≈ $21.33 / month** |

EBS volumes and snapshots are billed **even while the instance is stopped**; that is why they appear in
both columns at full price.

## Hidden or easy-to-miss charges

| Charge | Why it is easy to miss | How we avoid it |
|---|---|---|
| Elastic IP not attached to a running instance | Billed hourly while idle (also while the instance is stopped) | Core: none. Bonus: one, released by `99-cleanup.sh` (step 2 below); release it earlier if the teaching team does not approve it |
| Public IPv4 on a running instance | Charged since 2024 even without an Elastic IP | Stop the instance at the end of each session |
| EBS volumes of a stopped/terminated instance | Data volume has DeleteOnTermination = false | `99-cleanup.sh` deletes it explicitly |
| Old snapshots | Accumulate silently | `99-cleanup.sh` deletes all snapshots tagged `Project=campus-lab-hub` |
| Old S3 object versions | Versioning keeps every overwritten certificate | Cleanup deletes all versions and delete markers; a lifecycle rule could expire non-current versions |
| NAT Gateway | ~$0.045/h + per-GB even if unused | Not used (private subnet has no internet route by design) |
| CloudWatch detailed monitoring / alarms | Per-metric charges | Basic (free) monitoring only |
| Larger instance type for builds | Easy to forget to downsize | `t3.small` fixed in `03-ec2.sh` |

## Cleanup checklist

**How it was tested.** `scripts/99-cleanup.sh` was run on a separate throwaway stack built by
`scripts/98-cleanup-test.sh` (own name prefix and state file, so the real stack was untouched): VPC, 2 subnets,
2 route tables, IGW, security group, a versioned bucket holding 2 object versions, a volume, a snapshot and a
key pair. An independent check afterwards found **none** of them left (`evidence/98-cleanup-test.log`).
The first run of this test **found a bug**: old S3 versions were not deleted on Windows (the AWS CLI added a
hidden `\r` to each version ID), which would have left the bucket and its storage charges behind. Fixed in
`scripts/lib.sh` and re-tested: PASS. Not covered by the throwaway test: `terminate-instances` (no instance
launched, to save credit); it runs in the final cleanup of the real stack below. Also not covered: releasing
the bonus Elastic IP (added to `99-cleanup.sh` after the test). Check step 5 by hand.

1. `CONFIRM=yes bash scripts/99-cleanup.sh`
2. EC2 console → Instances: project instance **terminated**.
3. EC2 → Volumes: no `campus-lab-hub-*` volume.
4. EC2 → Snapshots (owned by me): none tagged `Project=campus-lab-hub`.
5. EC2 → Elastic IPs: list is empty.
6. S3: the `campus-lab-hub-certs-*` bucket no longer exists.
7. VPC console: `campus-lab-hub-vpc` and its subnets, route tables, IGW and security group are gone.
8. EC2 → Key pairs: `campus-lab-hub-key` gone; delete the local `~/.ssh/campus-lab-hub-key.pem`.
9. Learner Lab: click **End Lab**.
