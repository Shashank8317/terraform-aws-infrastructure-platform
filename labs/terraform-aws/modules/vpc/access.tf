resource "aws_security_group" "app" {
  description = "Private application instances"
  name        = "${var.name}-app"
  vpc_id      = aws_vpc.lab.id
}

resource "aws_security_group" "db" {
  description = "PostgreSQL from application group"
  name        = "${var.name}-db"
  vpc_id      = aws_vpc.lab.id
}

resource "aws_vpc_security_group_egress_rule" "postgres" {
  description                  = "Application traffic to PostgreSQL"
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.db.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_vpc_security_group_ingress_rule" "postgres" {
  description                  = "PostgreSQL from application instances"
  security_group_id            = aws_security_group.db.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

# Model S3 access without any NAT or public internet route.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.lab.id
  service_name      = "com.amazonaws.us-east-1.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.tier["app"].id]
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = "*"
      Action    = "s3:GetObject"
      Resource  = "arn:aws:s3:::${var.release_bucket}/releases/*"
      Condition = { ArnEquals = { "aws:PrincipalArn" = var.reader_arn } }
    }]
  })
}

resource "aws_vpc_security_group_egress_rule" "artifacts" {
  description       = "HTTPS to S3 via gateway endpoint"
  security_group_id = aws_security_group.app.id
  prefix_list_id    = aws_vpc_endpoint.s3.prefix_list_id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

output "app_group" {
  description = "Security group ID used by the EC2 instance."
  value       = aws_security_group.app.id
}
output "db_group" {
  description = "Security group ID used by PostgreSQL."
  value       = aws_security_group.db.id
}
output "postgres" {
  description = "Paired egress and ingress rules for PostgreSQL."
  value = [
    for rule in [aws_vpc_security_group_egress_rule.postgres, aws_vpc_security_group_ingress_rule.postgres] : {
      group = rule.security_group_id
      peer  = rule.referenced_security_group_id
      ports = [rule.ip_protocol, rule.from_port, rule.to_port]
    }
  ]
}
output "artifact_route" {
  description = "Gateway endpoint placement and HTTPS egress settings."
  value = {
    statements = jsondecode(aws_vpc_endpoint.s3.policy).Statement
    service    = aws_vpc_endpoint.s3.service_name
    gateway    = aws_vpc_endpoint.s3.vpc_endpoint_type
    vpc        = aws_vpc_endpoint.s3.vpc_id
    routes     = aws_vpc_endpoint.s3.route_table_ids
    via_s3     = aws_vpc_security_group_egress_rule.artifacts.prefix_list_id == aws_vpc_endpoint.s3.prefix_list_id
    group      = aws_vpc_security_group_egress_rule.artifacts.security_group_id
    ports      = [aws_vpc_security_group_egress_rule.artifacts.ip_protocol, aws_vpc_security_group_egress_rule.artifacts.from_port, aws_vpc_security_group_egress_rule.artifacts.to_port]
  }
}
