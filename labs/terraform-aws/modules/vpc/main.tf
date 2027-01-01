variable "name" {
  description = "Environment-specific name for this model."
  type        = string
}
variable "cidr" {
  description = "Aligned private IPv4 /16 supplied by the lab root."
  type        = string
}

variable "audit_bucket" {
  description = "Synthetic external destination for audit events."
  type        = string
}

locals {
  zones = ["us-east-1a", "us-east-1b"]
}

resource "aws_vpc" "lab" {
  cidr_block           = var.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

# Allocate non-overlapping /24s by tier, with no internet route.
resource "aws_subnet" "app" {
  count                   = length(local.zones)
  vpc_id                  = aws_vpc.lab.id
  availability_zone       = local.zones[count.index]
  cidr_block              = cidrsubnet(var.cidr, 8, count.index)
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.name}-app-${count.index}" }
}

resource "aws_subnet" "db" {
  count                   = length(local.zones)
  vpc_id                  = aws_vpc.lab.id
  availability_zone       = local.zones[count.index]
  cidr_block              = cidrsubnet(var.cidr, 8, 16 + count.index)
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.name}-db-${count.index}" }
}

resource "aws_flow_log" "rejects" {
  vpc_id               = aws_vpc.lab.id
  traffic_type         = "REJECT"
  log_destination_type = "s3"
  log_destination      = "arn:aws:s3:::${var.audit_bucket}/flow/"
}

output "dns" {
  description = "DNS settings for private endpoint resolution."
  value       = [aws_vpc.lab.enable_dns_support, aws_vpc.lab.enable_dns_hostnames]
}

output "flow_log" {
  description = "VPC reference, captured traffic and log destination."
  value = {
    vpc         = aws_flow_log.rejects.vpc_id
    traffic     = aws_flow_log.rejects.traffic_type
    destination = aws_flow_log.rejects.log_destination
  }
}

output "id" {
  description = "Identifier of the modeled VPC."
  value       = aws_vpc.lab.id
}
output "app_ids" {
  description = "Application subnet IDs in zone order."
  value       = aws_subnet.app[*].id
}
output "db_ids" {
  description = "Database subnet IDs in zone order."
  value       = aws_subnet.db[*].id
}
output "layout" {
  description = "Subnet CIDRs, zones, public address flags and VPC references."
  value = [for s in concat(aws_subnet.app, aws_subnet.db) : {
    cidr   = s.cidr_block
    zone   = s.availability_zone
    public = s.map_public_ip_on_launch
    vpc    = s.vpc_id
  }]
}
