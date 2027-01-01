variable "name" {
  description = "Synthetic bucket name for release artifacts."
  type        = string
}

variable "key_arn" {
  description = "Synthetic KMS key ARN for release objects."
  type        = string
}

variable "audit_bucket" {
  description = "Synthetic external destination for audit events."
  type        = string
}

resource "aws_s3_bucket" "artifacts" {
  bucket        = var.name
  force_destroy = false
}

resource "aws_s3_bucket_public_access_block" "private" {
  bucket                  = aws_s3_bucket.artifacts.bucket
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "history" {
  bucket = aws_s3_bucket.artifacts.bucket
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "at_rest" {
  bucket = aws_s3_bucket.artifacts.bucket
  rule {
    # The IAM decrypt condition matches object ARNs under releases/.
    bucket_key_enabled = false
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.key_arn
    }
  }
}

resource "aws_s3_bucket_logging" "access" {
  bucket        = aws_s3_bucket.artifacts.bucket
  target_bucket = var.audit_bucket
  target_prefix = "access/"
}

output "bucket" {
  description = "Name of the private release bucket."
  value       = aws_s3_bucket.artifacts.bucket
}
output "controls" {
  description = "Public access, versioning and encryption settings with target buckets."
  value = {
    blocks = [
      aws_s3_bucket_public_access_block.private.block_public_acls,
      aws_s3_bucket_public_access_block.private.ignore_public_acls,
      aws_s3_bucket_public_access_block.private.block_public_policy,
      aws_s3_bucket_public_access_block.private.restrict_public_buckets
    ]
    versioning    = aws_s3_bucket_versioning.history.versioning_configuration[0].status
    encryption    = one(one(aws_s3_bucket_server_side_encryption_configuration.at_rest.rule).apply_server_side_encryption_by_default).sse_algorithm
    key           = one(one(aws_s3_bucket_server_side_encryption_configuration.at_rest.rule).apply_server_side_encryption_by_default).kms_master_key_id
    force_destroy = aws_s3_bucket.artifacts.force_destroy
    bucket_key    = one(aws_s3_bucket_server_side_encryption_configuration.at_rest.rule).bucket_key_enabled
    audit_prefix  = aws_s3_bucket_logging.access.target_prefix
    audit         = aws_s3_bucket_logging.access.target_bucket
    targets = [
      aws_s3_bucket_logging.access.bucket,
      aws_s3_bucket_public_access_block.private.bucket,
      aws_s3_bucket_versioning.history.bucket,
      aws_s3_bucket_server_side_encryption_configuration.at_rest.bucket
    ]
  }
}

resource "aws_s3_bucket_policy" "transport" {
  bucket = aws_s3_bucket.artifacts.bucket
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = ["arn:aws:s3:::${var.name}", "arn:aws:s3:::${var.name}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
  depends_on = [aws_s3_bucket_public_access_block.private]
}

output "transport" {
  description = "Bucket and object policy requiring HTTPS."
  value = {
    bucket     = aws_s3_bucket_policy.transport.bucket
    statements = jsondecode(aws_s3_bucket_policy.transport.policy).Statement
  }
}
