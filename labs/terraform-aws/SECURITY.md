# Testing the Terraform design offline

The lab checks a proposed AWS configuration. The scanner reads Terraform source. Terraform evaluates plans against synthetic data. Neither check needs an account, a payment method or a live endpoint.

## 1. Reproduce the local run

Open a terminal in the repository root. The tools are already cached on this Mac.

```sh
cd labs/terraform-aws
./scripts/check.sh
```

On a fresh checkout, first run `./scripts/bootstrap.sh` once with internet access to download and verify the four tool archives. The lab uses Terraform 1.17.3, the AWS provider schema 6.75.0, [Trivy 0.77.0](https://github.com/aquasecurity/trivy/releases/tag/v0.77.0) and [terraform-docs 0.25.1](https://github.com/terraform-docs/terraform-docs/releases/tag/v0.25.1). The pinned digests are in [bootstrap.sh](scripts/bootstrap.sh).

[check.sh](scripts/check.sh) clears inherited credentials and Terraform flags, disables metadata discovery and restricts provider installation to the local mirror. It runs the [CI script](scripts/ci.py) inside a macOS sandbox that denies outbound IP connections. Local plugin sockets remain available. The Linux path lacks this OS-level block. Only the Mac run has been verified here.

## 2. Read the scan before changing the design

The [original scan](evidence/baseline.txt) recorded 13 findings across 10 rule IDs. Two were high, four medium and seven low. Findings describe what this scanner saw in the model. They do not establish that a running service was exposed.

| Area | Finding IDs | Change to the model |
| --- | --- | --- |
| EKS | AWS-0038, AWS-0039 | Include all five [control plane logs](https://docs.aws.amazon.com/eks/latest/userguide/control-plane-logs.html) and explicitly reference a KMS key for secrets. |
| S3 | AWS-0089, AWS-0132 | Move from AES256 to SSE-KMS and point access logs to a separate synthetic audit bucket. |
| RDS | AWS-0133, AWS-0176 | Enable IAM database authentication and seven days of encrypted performance metrics. |
| VPC | AWS-0178 | Record rejected traffic under a separate flow log prefix. |
| Network rules | AWS-0099, AWS-0124 | Describe each group and the purpose of each allowed connection. |

Changing S3 encryption affects the reader. The [S3 SSE-KMS guide](https://docs.aws.amazon.com/AmazonS3/latest/userguide/UsingKMSEncryption.html) explains why reads require decrypt permission. The [EC2 policy](modules/iam/main.tf) limits that permission to the artifact key, the regional S3 service and the release object prefix. The test compares the full statement list, including the conditions. The modeled keys, log bucket and their policies are external assumptions. The lab cannot verify authorization or delivery.

Trivy runs with a fresh temporary cache, updates and telemetry disabled, and [checks embedded in the binary](https://trivy.dev/docs/latest/advanced/air-gap/). The runner reads the JSON report, rejects empty results and blocks any reported Terraform failure regardless of severity. No findings were waived. This is a Terraform configuration scan. It does not cover OS packages, image vulnerabilities or runtime behavior.

The model gives each tier its own route table. The [gateway policy](modules/vpc/access.tf) matches the EC2 role ARN and the artifact release prefix. [Bucket controls](modules/s3/main.tf) deny insecure transport and explicitly keep S3 Bucket Keys disabled so the reader policy can match object-level encryption context. The test checks the intended relationships in the plan. It cannot prove that a request would succeed in AWS.

The [rescan](evidence/security.txt) recorded 94 passing evaluations and zero findings. The number of evaluations can change as configuration or rule versions change. Review new tool versions and findings before intentionally refreshing the snapshot.

## 3. Prove the tests can fail

[Terraform tests](tests/platform.tftest.hcl) include ten expected input rejections. They cover a public range, misaligned network, invalid octet, wrong prefix, IPv6, a leading zero, an empty range, a production label, an empty label and surrounding whitespace. Each rejection targets a specific variable. The other 17 tests include the lowest and highest supported private /16 ranges, tier isolation, recovery settings and a cross-module test in the alternate environment.

A [temporary fixture](scripts/regression.py) introduces 11 changes across the six modules. Both tools inspect the same disposable copy. The runner requires exactly the 11 named Terraform assertion failures and a failing Terraform test exit. Syntax errors, skipped runs and missing providers cannot count as successful negative controls.

| Deliberate change | Required Terraform failure | Observed Trivy rules |
| --- | --- | --- |
| Allow IMDS tokens to be optional | `private_compute` | AWS-0028 |
| Make RDS publicly accessible | `database_boundary` | AWS-0180 |
| Enable the public EKS endpoint | `private_control_plane` | AWS-0040, AWS-0041 |
| Disable one S3 public ACL safeguard | `private_versioned_artifacts` | AWS-0086 |
| Expand GetObject to all S3 actions | `separate_trust_and_release_read_access` | AWS-0345 |
| Widen S3 egress from 443 to 443–444 | `private_artifact_path` | None |
| Disable VPC DNS hostnames | `private_dns` | None |
| Route database subnets via the application table | `isolated_route_tables` | None |
| Replace GetObject with PutObject on the gateway | `release_gateway_identity` | None |
| Enable a bucket-level encryption context | `artifact_transport_and_recovery` | None |
| Stop copying database tags to snapshots | `database_recovery` | None |

The port change explains the value of keeping both tools. Trivy found several broadly risky settings. Only the project test knew this application permits exactly TCP 443 to the S3 prefix list.

## 4. Verify the pipeline itself

Run this from the lab directory when changing the runner or its checks.

```sh
python3 scripts/verify-ci.py
```

The [verification script](scripts/verify-ci.py) starts with an uninitialized temporary copy and reuses only the cached tools and provider mirror. It runs the same check script as the manual workflow. The following outcomes were observed locally.

| Scenario | Exit | Reason |
| --- | --- | --- |
| Non-plan command in a test | 1 | Stopped by the test convention check before initialization. |
| Missing default mock | 1 | Rejected before initialization. |
| Provider remapping | 1 | Rejected before initialization. |
| Public database | 1 | Blocked by AWS-0180 during scanning. |
| Missing approved inventory entry | 1 | The proposed resource set no longer matches the reviewed list. |
| Stale documentation | 1 | Generated module reference differs from the saved copy. |
| Stale portfolio counts | 1 | Generated results differ from verified.json. |
| Restored source and reference | 0 | All stages passed without a refresh. |

The restored run also left no Terraform state file. The convention check handles this lab's test file layout. It is not a general HCL parser or a security boundary. Review code before running it. The GitHub workflow stays manual and was not dispatched. No remote runner or cloud service was involved in verification.

## 5. Maintain the reference and evidence

After intentional changes to module descriptions, tests or expected results, regenerate the files and check them again.

```sh
./scripts/check.sh --refresh
./scripts/check.sh
```

The refresh writes [REFERENCE.md](REFERENCE.md) using [terraform-docs Markdown tables](https://terraform-docs.io/reference/markdown-table/), then updates the mock test list, security report and [counts](evidence/verified.json). It leaves the original scan untouched. Inspect the changes before sharing anything. The site embeds the two sanitized reports and the verified counts. The inventory stays under manual review even during refresh. Use `./scripts/check.sh --format` to reformat local Terraform files before verification. Keep raw diagnostic output, local paths, credentials and personal documents out of those files.
