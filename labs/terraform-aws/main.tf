variable "environment" {
  type        = string
  description = "Synthetic environment label used in resource names."
  default     = "dev"
  validation {
    condition     = contains(["dev", "test"], var.environment)
    error_message = "Use only dev or test for this local lab."
  }
}

variable "vpc_cidr" {
  type        = string
  description = "An aligned /16 in the private 10.0.0.0/8 range."
  default     = "10.42.0.0/16"
  validation {
    condition     = can(cidrnetmask(var.vpc_cidr)) && can(regex("^10\\.(0|[1-9][0-9]{0,2})\\.0\\.0/16$", var.vpc_cidr))
    error_message = "Use a valid 10.x.0.0/16 IPv4 network."
  }
}

locals {
  name = "portfolio-${var.environment}"
  # External dependencies represented by synthetic strings. No API lookups.
  audit_bucket = "${local.name}-mock-audit"
  key_prefix   = "arn:aws:kms:us-east-1:000000000000:key/00000000-0000-4000-8000-"
  artifact_key = "${local.key_prefix}000000000001"
  cluster_key  = "${local.key_prefix}000000000002"
  metrics_key  = "${local.key_prefix}000000000003"
}

module "vpc" {
  release_bucket = module.s3.bucket
  reader_arn     = module.iam.reader_arn
  audit_bucket   = local.audit_bucket
  source         = "./modules/vpc"
  name           = local.name
  cidr           = var.vpc_cidr
}

module "s3" {
  key_arn      = local.artifact_key
  audit_bucket = local.audit_bucket
  source       = "./modules/s3"
  name         = "${local.name}-mock-artifacts"
}

module "iam" {
  key_arn = local.artifact_key
  source  = "./modules/iam"
  name    = local.name
  bucket  = module.s3.bucket
}

module "ec2" {
  source    = "./modules/ec2"
  name      = local.name
  subnet_id = module.vpc.app_ids[0]
  group_id  = module.vpc.app_group
  profile   = module.iam.profile
}

module "rds" {
  metrics_key_arn = local.metrics_key
  source          = "./modules/rds"
  name            = local.name
  subnet_ids      = module.vpc.db_ids
  group_id        = module.vpc.db_group
}

module "eks" {
  key_arn    = local.cluster_key
  source     = "./modules/eks"
  name       = local.name
  subnet_ids = module.vpc.app_ids
  role_arn   = module.iam.cluster_arn
}

output "topology" {
  description = "Synthetic identifiers and placement from the planned resources."
  value = {
    network     = module.vpc.id
    application = module.ec2.settings.subnet
    database    = module.rds.settings.subnets
    cluster     = module.eks.settings.subnets
    artifacts   = module.s3.bucket
  }
}
