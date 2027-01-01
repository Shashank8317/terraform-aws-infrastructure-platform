variable "name" {
  description = "Environment-specific name for this model."
  type        = string
}
variable "bucket" {
  description = "Name of the private release bucket."
  type        = string
}

variable "key_arn" {
  description = "Synthetic KMS key ARN for release objects."
  type        = string
}

# Each AWS service has a dedicated trust relationship.
resource "aws_iam_role" "service" {
  for_each = toset(["ec2", "eks"])
  name     = "${var.name}-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "${each.key}.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "releases" {
  name = "read-releases"
  role = aws_iam_role.service["ec2"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "s3:GetObject"
      Resource = "arn:aws:s3:::${var.bucket}/releases/*"
      }, {
      Effect   = "Allow"
      Action   = "kms:Decrypt"
      Resource = var.key_arn
      Condition = {
        StringEquals = { "kms:ViaService" = "s3.us-east-1.amazonaws.com" }
        StringLike   = { "kms:EncryptionContext:aws:s3:arn" = "arn:aws:s3:::${var.bucket}/releases/*" }
      }
    }]
  })
}

resource "aws_iam_instance_profile" "app" {
  name = "${var.name}-app"
  role = aws_iam_role.service["ec2"].name
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.service["eks"].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

output "profile" {
  description = "EC2 instance profile with read access to release objects."
  value       = aws_iam_instance_profile.app.name
  depends_on  = [aws_iam_role_policy.releases]
}
output "cluster_arn" {
  description = "EKS role ARN after cluster policy attachment."
  value       = aws_iam_role.service["eks"].arn
  depends_on  = [aws_iam_role_policy_attachment.cluster]
}
output "permissions" {
  description = "Service trust statements, role bindings and release policy."
  value = {
    trust          = { for key, role in aws_iam_role.service : key => jsondecode(role.assume_role_policy).Statement }
    app_role       = aws_iam_instance_profile.app.role
    reader         = aws_iam_role_policy.releases.role
    statements     = jsondecode(aws_iam_role_policy.releases.policy).Statement
    cluster_role   = aws_iam_role_policy_attachment.cluster.role
    cluster_policy = aws_iam_role_policy_attachment.cluster.policy_arn
  }
}

output "reader_arn" {
  description = "Role ARN for the S3 gateway principal condition."
  value       = aws_iam_role.service["ec2"].arn
}
