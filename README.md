# Terraform AWS Infrastructure Platform

Model a private VPC and its EC2, RDS, S3, IAM and EKS dependencies with Terraform. All plans use a mock AWS provider. No account, credentials or cloud resources are needed.

## Run locally

Use Apple Silicon macOS or Linux x86-64 with Python 3.10+, Bash, curl, tar, shasum and unzip. The bootstrap step downloads pinned public tools. The verification uses the local provider mirror.

```sh
cd labs/terraform-aws
./scripts/bootstrap.sh
./scripts/check.sh
python3 scripts/verify-ci.py
```

Read the [architecture and design tradeoffs](labs/terraform-aws/README.md), inspect the [six modules](labs/terraform-aws/modules) or follow the [security walkthrough](labs/terraform-aws/SECURITY.md).

The [recorded checks](labs/terraform-aws/evidence/verified.json) cover 27 mock scenarios, 33 resource addresses, 11 deliberate regressions and 94 configuration checks. The manual Actions workflow runs the same plan-only checks. Never use standalone cloud plans or applies for this exercise.

[Portfolio walkthrough](https://shashank8317.github.io/terraform-aws/) · [Shashank M](https://github.com/Shashank8317)
