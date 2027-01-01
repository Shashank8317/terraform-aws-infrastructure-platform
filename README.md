# Terraform AWS Infrastructure Platform

Model a private VPC and its EC2, RDS, S3, IAM and EKS dependencies with Terraform. All plans use a mock AWS provider. No account, credentials or cloud resources are needed.

## End-to-end verification

**Passed locally · 1 January 2027** · [Tested commit `1825acd`](https://github.com/Shashank8317/terraform-aws-infrastructure-platform/commit/1825acd64a44c3db2a479c5dcbee5994a217ef9f)

A fresh clone reproduced the expected results. All **27 Terraform mock scenarios** passed. The AWS provider was mocked throughout.

| Check | Observed result |
| --- | --- |
| Plan validation | All 17 valid plans matched the same 33 resource addresses. Terraform rejected all 10 invalid inputs. |
| Security checks | Trivy passed 94 configuration checks with zero findings. Terraform assertions caught all 11 deliberate regressions. |
| CI failure handling | All seven failure fixtures stopped the build. The restored baseline passed without refreshing evidence or creating state. |

The source secret scan reported zero findings. These checks used synthetic data and did not assess package CVEs or live AWS behavior.

## Run locally

Use Apple Silicon macOS or Linux x86-64 with Python 3.10+, Bash, curl, tar, shasum and unzip. The bootstrap step downloads pinned public tools. The verification uses the local provider mirror.

```sh
cd labs/terraform-aws
./scripts/bootstrap.sh
./scripts/check.sh
python3 scripts/verify-ci.py
```

Read the [architecture and design tradeoffs](labs/terraform-aws/README.md), inspect the [six modules](labs/terraform-aws/modules) or follow the [security walkthrough](labs/terraform-aws/SECURITY.md).

Inspect the [recorded results](labs/terraform-aws/evidence/verified.json). Use the supplied plan-only checks. Do not run standalone cloud plans or applies.

[Portfolio walkthrough](https://shashank8317.github.io/terraform-aws/) · [Shashank M](https://github.com/Shashank8317)
