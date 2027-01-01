terraform {
  required_version = "= 1.17.3"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.75.0"
    }
  }
}

# Tests replace this configuration. An ordinary run has no valid AWS region
# and STS points at a closed loopback port, even outside the check script.
provider "aws" {
  region                   = "mock-only"
  skip_metadata_api_check  = true
  shared_config_files      = ["/dev/null"]
  shared_credentials_files = ["/dev/null"]
  endpoints {
    sts = "http://127.0.0.1:1"
  }
}
