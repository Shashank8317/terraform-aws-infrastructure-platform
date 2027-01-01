variable "release_bucket" {
  description = "Artifact bucket reachable through the application gateway."
  type        = string
}

variable "reader_arn" {
  description = "EC2 service role allowed to request release objects."
  type        = string
}

# Avoid implicit routing via the shared VPC main table.
resource "aws_route_table" "tier" {
  for_each = toset(["app", "db"])
  vpc_id   = aws_vpc.lab.id
  tags     = { Name = "${var.name}-${each.key}" }
}

resource "aws_route_table_association" "app" {
  count          = length(aws_subnet.app)
  subnet_id      = aws_subnet.app[count.index].id
  route_table_id = aws_route_table.tier["app"].id
}

resource "aws_route_table_association" "db" {
  count          = length(aws_subnet.db)
  subnet_id      = aws_subnet.db[count.index].id
  route_table_id = aws_route_table.tier["db"].id
}

output "routing" {
  description = "Per-tier route tables, VPC membership and explicit subnet associations."
  value = {
    tables = { for tier, table in aws_route_table.tier : tier => { id = table.id, vpc = table.vpc_id } }
    app    = { for binding in aws_route_table_association.app : binding.subnet_id => binding.route_table_id }
    db     = { for binding in aws_route_table_association.db : binding.subnet_id => binding.route_table_id }
  }
}
