# Terraform AWS Infrastructure Platform

**Verified locally with Terraform mock plans.** This exercise checks the design of a private application network without a cloud account. There are no deployment steps, real AMIs, access keys, remote backends or data lookups.

## Run the exercise

From the repository root, run the following commands.

```sh
cd labs/terraform-aws
./scripts/bootstrap.sh
./scripts/check.sh
python3 scripts/verify-ci.py
```

Repeat the last two commands to check the model and CI offline. The first run on a new machine downloads four pinned archives from HashiCorp and the GitHub releases of Trivy and terraform-docs, verifies their pinned SHA-256 hashes and builds a filesystem mirror under the ignored .tools directory. Supported packages are Apple Silicon macOS and x86_64 Linux. The scripts use Bash, Python 3.10+, curl, shasum, tar and unzip. No Python packages or container runtime are needed.

See the [security walkthrough](SECURITY.md) for the baseline, remediations, deliberate failures and CI exit checks. The [generated reference](REFERENCE.md) lists inputs, outputs and resources for the root and six modules.

Use the check script for this lab. Do not run standalone cloud plans, applies or destroys, and do not configure AWS credentials. Every test explicitly requests a plan from Terraform's [mock provider](https://developer.hashicorp.com/terraform/language/tests/mocking). The default provider uses a deliberately invalid region, disables metadata lookup and points STS at a closed loopback port as a fallback.

## How the pieces fit

```mermaid
flowchart TB
  subgraph VPC["VPC 10.42.0.0/16 · no internet gateway"]
    subgraph App["Application subnets · 10.42.0.0/24 and 10.42.1.0/24"]
      EC2["EC2 in zone A"]
      EKS["Private EKS API · zones A and B"]
    end
    subgraph Data["Database subnets · 10.42.16.0/24 and 10.42.17.0/24"]
      DB["RDS PostgreSQL subnet group"]
    end
    EC2 -->|TCP 5432 via security groups| DB
    EC2 -->|TCP 443 to S3 prefix list| RT["Application route table"]
    RT --> GW["S3 gateway endpoint"]
    DB --- DT["Database route table · no S3 endpoint"]
  end
  GW --> Bucket["Encrypted and versioned S3 bucket"]
  AppRole["IAM instance profile"] -.-> EC2
  AppRole -.->|GetObject under releases/| Bucket
  ClusterRole["IAM cluster role"] -.-> EKS
```

1. **Choose the input boundaries.** [main.tf](main.tf) accepts dev or test and an aligned 10.x.0.0/16. Invalid inputs fail validation. A second valid CIDR tests whether the subnet calculation is reusable.
2. **Split the VPC.** [VPC](modules/vpc/main.tf) adds eight subnet bits to the /16. Indexes 0 and 1 belong to applications, 16 and 17 to databases. Each pair spans two synthetic availability zones. The VPC sends rejected traffic records to a synthetic bucket. The database subnet group alone does not establish Multi-AZ failover.
3. **Connect only the required paths.** [Security groups](modules/vpc/access.tf) reference the other group for PostgreSQL rather than opening a CIDR range. The [route tables](modules/vpc/routes.tf) explicitly bind each subnet to its own tier. Only the application table uses the S3 endpoint. Its policy restricts reads to the EC2 principal and releases prefix. The bucket denies insecure transport on the bucket and its objects. There is no internet or NAT gateway.
4. **Separate trust from permissions.** [IAM](modules/iam/main.tf) gives EC2 and EKS independent trust policies. The instance role can read one release prefix. [S3](modules/s3/main.tf) models four public access blocks, versioning, access logging and SSE-KMS. The application role can request decryption through S3 for that release prefix.
5. **Attach workloads.** [EC2](modules/ec2/main.tf) requires IMDSv2 tokens, an encrypted root disk and private addressing. [RDS](modules/rds/main.tf) models a managed password, encryption, seven-day retention, deletion protection and a tagged final snapshot. [EKS](modules/eks/main.tf) models a private control plane, secret encryption and five log types. Worker nodes and an application runtime are outside the exercise.
6. **Test the contracts.** [The test file](tests/platform.tftest.hcl) assigns distinct fake IDs to resources during planning. Checks compare the actual planned attributes across module boundaries. Swapping database and application subnet references breaks the expected placement. No IDs are read from an account.

## Verification record

[Reviewed results](evidence/verified.json) cover 27 scenarios. Each of the 17 valid plans contains the same 33 resource addresses across six modules. The other ten inputs fail their declared validation rules. The additional unsafe fixture checks 11 regressions in a single disposable copy.

The end-to-end test changes both the environment and network. It follows the application subnet into the EKS subnet set, checks that RDS uses the database route table, and matches the PostgreSQL port to the security group rule. It also checks that the gateway and reader agree on the release prefix and that the decrypt permission uses the bucket key ARN. It verifies that access and flow logs reference the test audit bucket.

The [plan reader](scripts/plans.py) streams Terraform JSON events in memory. It compares valid plan addresses and operations with the [reviewed inventory](tests/expected-resources.txt). A proposed create action in this inventory describes the mock plan only. No action runs. Keep the inventory separate from generated evidence so a new resource requires deliberate review.

## What the runner does

| Stage | Purpose |
| --- | --- |
| Format | Check recursive Terraform formatting and show any differences. |
| Initialize | Use the local provider mirror and read-only [lock file](.terraform.lock.hcl) with backend initialization disabled. |
| Validate | Check resource types and arguments against the installed AWS provider schema. |
| Scan | Block any Terraform misconfiguration detected by the pinned embedded Trivy checks. |
| Test | Evaluate synthetic plans, including expected rejections of invalid inputs. |
| Negative controls | Introduce 11 changes in a temporary copy and verify named Terraform failures and expected Trivy rules. |
| Documentation | Compare the generated reference and sanitized summaries against the saved files. |

The wrapper starts the local CI process with an empty inherited environment, a dedicated home directory, disabled metadata discovery and no direct registry fallback. On this Mac it denies outbound IP connections for the entire check script and its child tools while allowing local Unix sockets. On Linux it uses the same isolated environment and mirror without the macOS network sandbox. The optional [CI workflow](../../.github/workflows/terraform-mocks.yml) is manual, limited to main on a public repository and has no publishing step. It has not been run remotely.

On first initialization, Terraform may label the filesystem mirror installation “unauthenticated” because the mirror does not serve registry signatures. The bootstrap verifies the archives and Terraform enforces the locked package hashes. The [CLI](https://releases.hashicorp.com/terraform/1.17.3/) and [provider](https://releases.hashicorp.com/terraform-provider-aws/6.75.0/) versions are pinned in [versions.tf](versions.tf).

## Evidence and limitations

[Mock plan results](evidence/mock-tests.txt) and [security results](evidence/security.txt) are sanitized summaries. The [original scan](evidence/baseline.txt) records findings before remediation. The source contains synthetic KMS identifiers, bucket names and a fake AMI. The lab does not create the audit destination, keys or any cloud resources.

The checks cannot establish AWS API acceptance, effective permissions, network reachability, actual log delivery, failover or cluster health. There is no cloud teardown. The generated .terraform directory and repository-local .tools/terraform cache can be discarded separately if space is needed. Preserve the lock file and review generated evidence before publication.
