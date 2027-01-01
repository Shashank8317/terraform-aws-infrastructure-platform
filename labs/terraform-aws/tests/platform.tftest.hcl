mock_provider "aws" {
  override_during = plan
  mock_resource "aws_vpc" {
    defaults = { id = "vpc-00000000000000001", main_route_table_id = "rtb-00000000000000000" }
  }
  mock_resource "aws_vpc_endpoint" {
    defaults = { prefix_list_id = "pl-00000001" }
  }
}

run "private_subnet_layout" {
  command = plan
  assert {
    condition = (
      [for s in module.vpc.layout : s.cidr] == ["10.42.0.0/24", "10.42.1.0/24", "10.42.16.0/24", "10.42.17.0/24"] &&
      [for s in module.vpc.layout : s.zone] == ["us-east-1a", "us-east-1b", "us-east-1a", "us-east-1b"] &&
      alltrue([for s in module.vpc.layout : !s.public && s.vpc == module.vpc.id])
    )
    error_message = "Both tiers need distinct private /24s in both zones of the same VPC."
  }
}

run "reject_public_range" {
  command = plan
  variables { vpc_cidr = "192.0.0.0/16" }
  expect_failures = [var.vpc_cidr]
}

run "reject_misaligned_network" {
  command = plan
  variables { vpc_cidr = "10.42.8.0/16" }
  expect_failures = [var.vpc_cidr]
}

run "reject_production_label" {
  command = plan
  variables { environment = "prod" }
  expect_failures = [var.environment]
}

run "private_versioned_artifacts" {
  command = plan
  assert {
    condition = (
      alltrue(module.s3.controls.blocks) &&
      module.s3.controls.versioning == "Enabled" &&
      module.s3.controls.encryption == "aws:kms" && module.s3.controls.key == local.artifact_key &&
      alltrue([for bucket in module.s3.controls.targets : bucket == module.s3.bucket])
    )
    error_message = "The artifact bucket needs all four public access blocks, encryption and versioning."
  }
}

run "separate_trust_and_release_read_access" {
  command = plan
  variables { environment = "test" }
  assert {
    condition = (
      module.iam.permissions.app_role == "portfolio-test-ec2" &&
      module.iam.permissions.reader == module.iam.permissions.app_role &&
      module.iam.permissions.cluster_role == "portfolio-test-eks" &&
      module.iam.permissions.cluster_policy == "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy" &&
      alltrue([for service, statements in module.iam.permissions.trust : statements == [{
        Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "${service}.amazonaws.com" }
      }]])
    )
    error_message = "Trust must be service-specific and the cluster policy must stay on the EKS role."
  }
  assert {
    condition = module.iam.permissions.statements == [{
      Effect = "Allow", Action = "s3:GetObject", Resource = "arn:aws:s3:::portfolio-test-mock-artifacts/releases/*"
      }, {
      Effect = "Allow", Action = "kms:Decrypt", Resource = module.s3.controls.key
      Condition = {
        StringEquals = { "kms:ViaService" = "s3.us-east-1.amazonaws.com" }
        StringLike   = { "kms:EncryptionContext:aws:s3:arn" = "arn:aws:s3:::portfolio-test-mock-artifacts/releases/*" }
      }
    }]
    error_message = "Only release reads and S3-mediated decryption for that prefix are allowed."
  }
}

# Give each tier its own deterministic IDs to catch swapped connections.
override_resource {
  target          = module.vpc.aws_subnet.app[0]
  override_during = plan
  values          = { id = "subnet-00000000000000001" }
}

override_resource {
  target          = module.vpc.aws_subnet.app[1]
  override_during = plan
  values          = { id = "subnet-00000000000000002" }
}

override_resource {
  target          = module.vpc.aws_subnet.db[0]
  override_during = plan
  values          = { id = "subnet-00000000000000003" }
}

override_resource {
  target          = module.vpc.aws_subnet.db[1]
  override_during = plan
  values          = { id = "subnet-00000000000000004" }
}

override_resource {
  target          = module.vpc.aws_security_group.app
  override_during = plan
  values          = { id = "sg-00000000000000001" }
}

override_resource {
  target          = module.vpc.aws_security_group.db
  override_during = plan
  values          = { id = "sg-00000000000000002" }
}

override_resource {
  target          = module.iam.aws_iam_role.service["eks"]
  override_during = plan
  values          = { arn = "arn:aws:iam::000000000000:role/mock-cluster" }
}

run "private_compute" {
  command = plan
  assert {
    condition = (
      output.topology.application == "subnet-00000000000000001" &&
      module.ec2.settings.groups == toset([module.vpc.app_group]) &&
      module.ec2.settings.profile == module.iam.profile &&
      !module.ec2.settings.public &&
      module.ec2.settings.tokens == "required" &&
      module.ec2.settings.encrypted
    )
    error_message = "EC2 needs the private app subnet, app group and role, IMDSv2 and encrypted storage."
  }
}

run "database_boundary" {
  command = plan
  assert {
    condition = (
      output.topology.database == toset(["subnet-00000000000000003", "subnet-00000000000000004"]) &&
      module.rds.settings.attached &&
      module.rds.settings.groups == toset([module.vpc.db_group]) &&
      module.rds.settings.port == 5432 &&
      module.rds.settings.managed &&
      module.rds.settings.encrypted &&
      !module.rds.settings.public &&
      module.rds.settings.retention >= 7 &&
      module.rds.settings.protected
    )
    error_message = "Postgres must use the database tier, managed password, private access, encryption, backups and deletion protection."
  }
  assert {
    condition = (
      module.vpc.postgres[0].group == module.vpc.app_group &&
      module.vpc.postgres[0].peer == module.vpc.db_group &&
      module.vpc.postgres[1].group == module.vpc.db_group &&
      module.vpc.postgres[1].peer == module.vpc.app_group &&
      alltrue([for rule in module.vpc.postgres : rule.ports == ["tcp", 5432, 5432]])
    )
    error_message = "The paired security group rules must allow TCP 5432 from the app to the database."
  }
}

run "private_control_plane" {
  command = plan
  assert {
    condition = (
      output.topology.cluster == toset(["subnet-00000000000000001", "subnet-00000000000000002"]) &&
      module.eks.settings.role == "arn:aws:iam::000000000000:role/mock-cluster" &&
      module.eks.settings.private &&
      !module.eks.settings.public &&
      contains(module.eks.settings.logs, "audit")
    )
    error_message = "EKS needs both app subnets, the cluster identity, a private endpoint and audit logs."
  }
}

run "private_artifact_path" {
  command = plan
  assert {
    condition = (
      module.vpc.artifact_route.service == "com.amazonaws.us-east-1.s3" &&
      module.vpc.artifact_route.gateway == "Gateway" &&
      module.vpc.artifact_route.vpc == module.vpc.id &&
      module.vpc.artifact_route.routes == toset(["rtb-00000000000000001"]) &&
      module.vpc.artifact_route.via_s3 &&
      module.vpc.artifact_route.group == module.vpc.app_group &&
      module.vpc.artifact_route.ports == ["tcp", 443, 443]
    )
    error_message = "The S3 gateway must use only the application route table and the app must target its prefix list on TCP 443."
  }
}

run "alternate_network" {
  command = plan
  variables { vpc_cidr = "10.99.0.0/16" }
  assert {
    condition     = [for s in module.vpc.layout : s.cidr] == ["10.99.0.0/24", "10.99.1.0/24", "10.99.16.0/24", "10.99.17.0/24"]
    error_message = "Subnet allocation must follow the VPC input."
  }
}

run "reject_oversized_octet" {
  command = plan
  variables { vpc_cidr = "10.999.0.0/16" }
  expect_failures = [var.vpc_cidr]
}

run "reject_wrong_prefix_length" {
  command = plan
  variables { vpc_cidr = "10.42.0.0/24" }
  expect_failures = [var.vpc_cidr]
}

run "reject_ipv6" {
  command = plan
  variables { vpc_cidr = "fd00::/16" }
  expect_failures = [var.vpc_cidr]
}

run "audit_destinations" {
  command = plan
  assert {
    condition = (
      module.s3.controls.audit == "portfolio-dev-mock-audit" &&
      module.s3.controls.audit != module.s3.bucket &&
      module.vpc.flow_log.vpc == module.vpc.id &&
      module.vpc.flow_log.traffic == "REJECT" &&
      module.vpc.flow_log.destination == "arn:aws:s3:::portfolio-dev-mock-audit/flow/"
    )
    error_message = "Access logs and rejected VPC traffic must reach the separate audit destination."
  }
}

run "control_plane_and_database_controls" {
  command = plan
  assert {
    condition = (
      module.eks.settings.logs == toset(["api", "audit", "authenticator", "controllerManager", "scheduler"]) &&
      contains(module.eks.settings.resources, "secrets") &&
      module.eks.settings.key == local.cluster_key &&
      module.rds.settings.iam_auth &&
      module.rds.settings.metrics &&
      module.rds.settings.metrics_key == local.metrics_key &&
      length(distinct([module.eks.settings.key, module.rds.settings.metrics_key, module.s3.controls.key])) == 3
    )
    error_message = "Enable five log types, secret encryption, IAM authentication and separately keyed database metrics."
  }
}

override_resource {
  target          = module.vpc.aws_route_table.tier["app"]
  override_during = plan
  values          = { id = "rtb-00000000000000001" }
}

override_resource {
  target          = module.vpc.aws_route_table.tier["db"]
  override_during = plan
  values          = { id = "rtb-00000000000000002" }
}

override_resource {
  target          = module.iam.aws_iam_role.service["ec2"]
  override_during = plan
  values          = { arn = "arn:aws:iam::000000000000:role/mock-reader" }
}

run "isolated_route_tables" {
  command = plan
  assert {
    condition = (
      module.vpc.routing.tables.app.id != module.vpc.routing.tables.db.id &&
      alltrue([for table in module.vpc.routing.tables : table.vpc == output.topology.network]) &&
      module.vpc.routing.app == {
        "subnet-00000000000000001" = "rtb-00000000000000001"
        "subnet-00000000000000002" = "rtb-00000000000000001"
      } &&
      module.vpc.routing.db == {
        "subnet-00000000000000003" = "rtb-00000000000000002"
        "subnet-00000000000000004" = "rtb-00000000000000002"
      }
    )
    error_message = "Each app and database subnet must use the route table for its own tier."
  }
}

run "release_gateway_identity" {
  command = plan
  variables { environment = "test" }
  assert {
    condition = (
      module.iam.reader_arn == "arn:aws:iam::000000000000:role/mock-reader" &&
      module.vpc.artifact_route.statements == [{
        Effect    = "Allow"
        Principal = "*"
        Action    = "s3:GetObject"
        Resource  = "arn:aws:s3:::portfolio-test-mock-artifacts/releases/*"
        Condition = { ArnEquals = { "aws:PrincipalArn" = module.iam.reader_arn } }
      }]
    )
    error_message = "The gateway must allow only the instance role to fetch release objects."
  }
}

run "artifact_transport_and_recovery" {
  command = plan
  assert {
    condition = (
      !module.s3.controls.force_destroy &&
      !module.s3.controls.bucket_key &&
      module.s3.controls.audit_prefix == "access/" &&
      module.s3.transport.bucket == output.topology.artifacts &&
      module.s3.transport.statements == [{
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = ["arn:aws:s3:::portfolio-dev-mock-artifacts", "arn:aws:s3:::portfolio-dev-mock-artifacts/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      }]
    )
    error_message = "Require TLS for the bucket and objects, object-level KMS context, audit prefix and non-forced deletion."
  }
}

run "database_recovery" {
  command = plan
  variables { environment = "test" }
  assert {
    condition = (
      module.rds.settings.engine == "postgres" &&
      !module.rds.settings.skip_snapshot &&
      module.rds.settings.snapshot == "portfolio-test-final" &&
      module.rds.settings.copy_tags &&
      module.rds.settings.metric_days == 7
    )
    error_message = "Require a named PostgreSQL final snapshot with tags and seven days of metrics."
  }
}

run "private_dns" {
  command = plan
  assert {
    condition     = alltrue(module.vpc.dns)
    error_message = "DNS support and hostnames must both be enabled for the private API."
  }
}

run "test_environment_end_to_end" {
  command = plan
  variables {
    environment = "test"
    vpc_cidr    = "10.255.0.0/16"
  }
  assert {
    condition = (
      output.topology.network == "vpc-00000000000000001" &&
      [for s in module.vpc.layout : s.cidr] == ["10.255.0.0/24", "10.255.1.0/24", "10.255.16.0/24", "10.255.17.0/24"] &&
      contains(output.topology.cluster, output.topology.application) &&
      output.topology.cluster == toset(keys(module.vpc.routing.app)) &&
      output.topology.database == toset(keys(module.vpc.routing.db)) &&
      module.rds.settings.port == module.vpc.postgres[0].ports[1] &&
      module.ec2.settings.profile == "portfolio-test-app" &&
      module.ec2.settings.groups == toset([module.vpc.artifact_route.group]) &&
      module.vpc.artifact_route.statements[0].Resource == module.iam.permissions.statements[0].Resource &&
      module.iam.permissions.statements[1].Resource == module.s3.controls.key &&
      output.topology.artifacts == "portfolio-test-mock-artifacts" &&
      module.s3.controls.audit == "portfolio-test-mock-audit" &&
      module.vpc.flow_log.destination == "arn:aws:s3:::portfolio-test-mock-audit/flow/"
    )
    error_message = "The alternate environment must keep subnet placement, release permissions, KMS key and audit destinations consistent across all six modules."
  }
}

run "lower_private_boundary" {
  command = plan
  variables { vpc_cidr = "10.0.0.0/16" }
  assert {
    condition     = module.vpc.layout[0].cidr == "10.0.0.0/24" && module.vpc.layout[3].cidr == "10.0.17.0/24"
    error_message = "The lowest private /16 must allocate both tiers."
  }
}

run "reject_ambiguous_octet" {
  command = plan
  variables { vpc_cidr = "10.042.0.0/16" }
  expect_failures = [var.vpc_cidr]
}

run "reject_empty_range" {
  command = plan
  variables { vpc_cidr = "" }
  expect_failures = [var.vpc_cidr]
}

run "reject_empty_environment" {
  command = plan
  variables { environment = "" }
  expect_failures = [var.environment]
}

run "reject_whitespace" {
  command = plan
  variables { environment = "dev " }
  expect_failures = [var.environment]
}
