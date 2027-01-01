variable "name" {
  description = "Environment-specific name for this model."
  type        = string
}
variable "subnet_ids" {
  description = "Two private subnet IDs, one per modeled availability zone."
  type        = list(string)
}
variable "group_id" {
  description = "Security group ID for this tier."
  type        = string
}

variable "metrics_key_arn" {
  description = "Synthetic KMS key ARN for database performance metrics."
  type        = string
}

resource "aws_db_subnet_group" "db" {
  name       = "${var.name}-data"
  subnet_ids = var.subnet_ids
}

resource "aws_db_instance" "postgres" {
  identifier                            = "${var.name}-postgres"
  db_subnet_group_name                  = aws_db_subnet_group.db.name
  vpc_security_group_ids                = [var.group_id]
  engine                                = "postgres"
  port                                  = 5432
  instance_class                        = "db.t3.micro"
  allocated_storage                     = 20
  iam_database_authentication_enabled   = true
  performance_insights_enabled          = true
  performance_insights_kms_key_id       = var.metrics_key_arn
  performance_insights_retention_period = 7
  username                              = "labadmin"
  manage_master_user_password           = true
  storage_encrypted                     = true
  publicly_accessible                   = false
  backup_retention_period               = 7
  deletion_protection                   = true
  skip_final_snapshot                   = false
  copy_tags_to_snapshot                 = true
  final_snapshot_identifier             = "${var.name}-final"
}

output "settings" {
  description = "Database placement, password management, access and recovery settings."
  value = {
    subnets       = aws_db_subnet_group.db.subnet_ids
    attached      = aws_db_instance.postgres.db_subnet_group_name == aws_db_subnet_group.db.name
    groups        = aws_db_instance.postgres.vpc_security_group_ids
    port          = aws_db_instance.postgres.port
    iam_auth      = aws_db_instance.postgres.iam_database_authentication_enabled
    metrics       = aws_db_instance.postgres.performance_insights_enabled
    metrics_key   = aws_db_instance.postgres.performance_insights_kms_key_id
    managed       = aws_db_instance.postgres.manage_master_user_password
    encrypted     = aws_db_instance.postgres.storage_encrypted
    public        = aws_db_instance.postgres.publicly_accessible
    retention     = aws_db_instance.postgres.backup_retention_period
    engine        = aws_db_instance.postgres.engine
    metric_days   = aws_db_instance.postgres.performance_insights_retention_period
    skip_snapshot = aws_db_instance.postgres.skip_final_snapshot
    snapshot      = aws_db_instance.postgres.final_snapshot_identifier
    copy_tags     = aws_db_instance.postgres.copy_tags_to_snapshot
    protected     = aws_db_instance.postgres.deletion_protection
  }
}
