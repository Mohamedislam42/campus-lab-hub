# IAM permission matrix (R3)

## Constraint

The AWS Academy Learner Lab does not allow creating IAM users, roles or policies. As the brief permits,
the EC2 instance uses the pre-provisioned **`LabInstanceProfile`**, which contains the role **`LabRole`**.
The team works through the lab's federated role **`voclabs`** with temporary keys.

`LabRole` attached policies (from `aws iam list-attached-role-policies --role-name LabRole`, measured):

- `AmazonSSMManagedInstanceCore`, `AmazonEKSClusterPolicy`, `AmazonEKSWorkerNodePolicy`,
  `AmazonEC2ContainerRegistryReadOnly` (AWS managed)
- three lab-specific `VocLabPolicy1/2/3` customer policies, which grant broad service access (including S3)
  but deny IAM user/role/policy creation.

`LabRole` is therefore **broader than least privilege**. The table below shows the permissions the
workload **actually needs**; this is the policy we would attach in a normal account (see the end).

## Matrix

| Principal | Needs to | AWS actions | Resource | Granted by |
|---|---|---|---|---|
| Team member (operator) | Create/inspect network | `ec2:CreateVpc`, `CreateSubnet`, `CreateRouteTable`, `CreateRoute`, `CreateInternetGateway`, `AttachInternetGateway`, `CreateSecurityGroup`, `AuthorizeSecurityGroupIngress`, `Describe*` | project VPC resources | `voclabs` role |
| Team member (operator) | Launch/stop instance, pass the role | `ec2:RunInstances`, `StartInstances`, `StopInstances`, `TerminateInstances`, `CreateKeyPair`, `iam:PassRole` (LabRole) | project instance | `voclabs` role |
| Team member (operator) | Data volume, backup, restore | `ec2:CreateVolume`, `AttachVolume`, `DetachVolume`, `DeleteVolume`, `CreateSnapshot`, `DeleteSnapshot`, `DescribeVolumes`, `DescribeSnapshots` | project volumes/snapshots | `voclabs` role |
| Team member (operator) | Create and configure bucket | `s3:CreateBucket`, `PutBucketVersioning`, `PutBucketPublicAccessBlock`, `PutEncryptionConfiguration`, `ListBucketVersions`, `DeleteObjectVersion`, `DeleteBucket` | certificate bucket | `voclabs` role |
| EC2 workload (app container) | Upload a certificate | `s3:PutObject` | `arn:aws:s3:::<bucket>/certificates/*` | `LabRole` via instance profile |
| EC2 workload (app container) | Presigned download, old versions | `s3:GetObject`, `s3:GetObjectVersion` | `arn:aws:s3:::<bucket>/certificates/*` | `LabRole` |
| EC2 workload (app container) | List versions, health check | `s3:ListBucketVersions`, `s3:ListBucket` | `arn:aws:s3:::<bucket>` | `LabRole` |
| EC2 workload | Anything in IAM | — (must be denied) | — | denied (tested) |
| Public user (browser) | Download one certificate | none: uses a presigned URL that expires in 300 s | one object version | signature of `LabRole` |

## Why an instance role instead of access keys

- No long-lived secret exists on disk, in `.env`, in the image or in Git, so nothing can leak from them.
- The instance metadata service issues **temporary** credentials that rotate automatically.
- Access is tied to the instance, and is removed by detaching the profile; no key rotation is needed.
- boto3 finds the credentials automatically (default credential chain), so the code has no AWS secrets.
- IMDSv2 is **required** (token-based), with hop limit 2 so the container (one network hop behind the
  host) can reach it, while still blocking simple SSRF-style metadata requests.

## Tests (see docs/test-results.md, T6)

| Test | Command (run on the EC2 instance, using the instance role) | Expected | Result |
|---|---|---|---|
| Allowed | `aws s3api list-object-versions --bucket <bucket>` | object list | see `evidence/` |
| Denied | `aws iam create-user --user-name t6-denied-test` | `AccessDenied` | see `evidence/` |

## Least-privilege policy we would attach in a normal account

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "CertificateObjects",
      "Effect": "Allow",
      "Action": ["s3:PutObject", "s3:GetObject", "s3:GetObjectVersion"],
      "Resource": "arn:aws:s3:::BUCKET_NAME/certificates/*"
    },
    {
      "Sid": "CertificateBucket",
      "Effect": "Allow",
      "Action": ["s3:ListBucket", "s3:ListBucketVersions"],
      "Resource": "arn:aws:s3:::BUCKET_NAME"
    }
  ]
}
```
