variable "name" {
  description = "Environment-specific name for this model."
  type        = string
}
variable "subnet_ids" {
  description = "Two private subnet IDs, one per modeled availability zone."
  type        = list(string)
}
variable "role_arn" {
  description = "Cluster service role ARN from the IAM module."
  type        = string
}

variable "key_arn" {
  description = "Synthetic KMS key ARN for Kubernetes secrets."
  type        = string
}

# Control plane only. No nodes or workloads are created in this lab.
resource "aws_eks_cluster" "control" {
  name                      = "${var.name}-cluster"
  role_arn                  = var.role_arn
  enabled_cluster_log_types = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
  encryption_config {
    resources = ["secrets"]
    provider {
      key_arn = var.key_arn
    }
  }
  vpc_config {
    subnet_ids              = var.subnet_ids
    endpoint_private_access = true
    endpoint_public_access  = false
  }
}

output "settings" {
  description = "API visibility, subnet placement, identity and control plane logging."
  value = {
    subnets   = aws_eks_cluster.control.vpc_config[0].subnet_ids
    role      = aws_eks_cluster.control.role_arn
    private   = aws_eks_cluster.control.vpc_config[0].endpoint_private_access
    public    = aws_eks_cluster.control.vpc_config[0].endpoint_public_access
    key       = one(one(aws_eks_cluster.control.encryption_config).provider).key_arn
    resources = one(aws_eks_cluster.control.encryption_config).resources
    logs      = aws_eks_cluster.control.enabled_cluster_log_types
  }
}
