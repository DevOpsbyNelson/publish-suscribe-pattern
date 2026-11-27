# Unit tests for the aurora module. The AWS provider is mocked: no credentials needed, nothing is
# created. Run from modules/aurora: terraform init && terraform test

mock_provider "aws" {
  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:123456789012:key/mock"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/mock"
    }
  }

  mock_resource "aws_rds_cluster" {
    defaults = {
      master_user_secret = [{
        secret_arn    = "arn:aws:secretsmanager:us-east-1:123456789012:secret:rds!cluster-mock"
        kms_key_id    = "arn:aws:kms:us-east-1:123456789012:key/mock"
        secret_status = "active"
      }]
    }
  }
}

variables {
  name               = "test-db"
  vpc_id             = "vpc-0123456789abcdef0"
  subnet_ids         = ["subnet-a", "subnet-b", "subnet-c"]
  availability_zones = ["us-east-1a", "us-east-1b", "us-east-1c"]
  database_name      = "app"
  master_username    = "dbadmin"
  engine_version     = "17.5"
  instance_class     = "db.serverless"
  instance_count     = 1
}

run "cluster_is_secure_by_default" {
  # Applied against the mock, so the KMS key ARN is known.

  assert {
    condition     = aws_rds_cluster.this.storage_encrypted && aws_rds_cluster.this.kms_key_id == aws_kms_key.this.arn
    error_message = "Storage must be encrypted with the module's KMS key."
  }

  assert {
    condition     = aws_rds_cluster.this.manage_master_user_password && aws_rds_cluster.this.master_password == null
    error_message = "The master password must be managed by RDS in Secrets Manager, never set in Terraform."
  }

  assert {
    condition     = aws_rds_cluster.this.iam_database_authentication_enabled
    error_message = "IAM database authentication must be enabled."
  }

  assert {
    condition     = aws_rds_cluster.this.deletion_protection && !aws_rds_cluster.this.skip_final_snapshot
    error_message = "By default the cluster must be protected and snapshotted on delete."
  }

  assert {
    condition     = alltrue([for i in aws_rds_cluster_instance.this : !i.publicly_accessible])
    error_message = "Instances must never be publicly accessible."
  }

  assert {
    condition     = aws_kms_key.this.enable_key_rotation
    error_message = "The KMS key must rotate."
  }
}

run "tls_is_required" {
  command = plan

  assert {
    condition     = one([for p in aws_rds_cluster_parameter_group.this.parameter : p.value if p.name == "rds.force_ssl"]) == "1"
    error_message = "rds.force_ssl must be 1."
  }
}

run "parameter_group_family_follows_the_major_version" {
  command = plan

  variables {
    engine_version = "16.8"
  }

  assert {
    condition     = aws_rds_cluster_parameter_group.this.family == "aurora-postgresql16"
    error_message = "The parameter group family must match the engine's major version."
  }
}

run "serverless_can_pause_at_zero" {
  command = plan

  variables {
    serverless_min_acu = 0
    serverless_max_acu = 2
  }

  assert {
    condition     = aws_rds_cluster.this.serverlessv2_scaling_configuration[0].min_capacity == 0 && aws_rds_cluster.this.serverlessv2_scaling_configuration[0].seconds_until_auto_pause == 300
    error_message = "A 0 ACU minimum must set the auto-pause delay."
  }
}

run "serverless_without_pause" {
  command = plan

  variables {
    serverless_min_acu = 0.5
  }

  assert {
    # The provider reports an unset value as 0.
    condition     = coalesce(aws_rds_cluster.this.serverlessv2_scaling_configuration[0].seconds_until_auto_pause, 0) == 0
    error_message = "seconds_until_auto_pause is only valid with a 0 ACU minimum."
  }
}

run "provisioned_has_no_serverless_scaling" {
  command = plan

  variables {
    instance_class = "db.r7g.large"
  }

  assert {
    condition     = length(aws_rds_cluster.this.serverlessv2_scaling_configuration) == 0
    error_message = "Provisioned instance classes must not get a Serverless v2 scaling block."
  }
}

run "instances_are_spread_over_zones" {
  command = plan

  variables {
    instance_count = 4
  }

  assert {
    condition     = [for i in aws_rds_cluster_instance.this : i.availability_zone] == ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1a"]
    error_message = "Instances must go round-robin over the zones."
  }
}

run "ingress_only_on_the_postgres_port" {
  command = plan

  variables {
    allowed_cidr_blocks        = ["10.0.0.0/16", "192.168.0.0/24"]
    allowed_security_group_ids = ["sg-0123456789abcdef0"]
  }

  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.cidr) == 2 && length(aws_vpc_security_group_ingress_rule.security_group) == 1
    error_message = "Each CIDR and security group needs its own rule."
  }

  assert {
    condition = alltrue(concat(
      [for r in aws_vpc_security_group_ingress_rule.cidr : r.from_port == 5432 && r.to_port == 5432 && r.ip_protocol == "tcp"],
      [for r in aws_vpc_security_group_ingress_rule.security_group : r.from_port == 5432 && r.to_port == 5432 && r.ip_protocol == "tcp"],
    ))
    error_message = "Rules must only open TCP 5432."
  }
}

run "monitoring_role_only_when_needed" {
  command = plan

  assert {
    condition     = length(aws_iam_role.monitoring) == 0
    error_message = "No Enhanced Monitoring role when monitoring is off."
  }
}

run "monitoring_role_is_wired" {
  variables {
    monitoring_interval          = 60
    performance_insights_enabled = true
  }

  assert {
    condition     = length(aws_iam_role.monitoring) == 1 && aws_rds_cluster_instance.this[0].monitoring_role_arn == aws_iam_role.monitoring[0].arn
    error_message = "Enhanced Monitoring must use the module's role."
  }

  assert {
    condition     = aws_rds_cluster_instance.this[0].performance_insights_retention_period == 7
    error_message = "Performance Insights must keep the free 7 days."
  }

  assert {
    condition     = output.master_user_secret_arn == "arn:aws:secretsmanager:us-east-1:123456789012:secret:rds!cluster-mock"
    error_message = "The secret ARN must be exposed."
  }
}

run "final_snapshot_is_named" {
  command = plan

  variables {
    skip_final_snapshot = false
  }

  assert {
    condition     = aws_rds_cluster.this.final_snapshot_identifier == "test-db-final"
    error_message = "The final snapshot must be named <name>-final."
  }
}

run "rejects_open_world_ingress" {
  command = plan

  variables {
    allowed_cidr_blocks = ["0.0.0.0/0"]
  }

  expect_failures = [var.allowed_cidr_blocks]
}

run "rejects_one_subnet" {
  command = plan

  variables {
    subnet_ids = ["subnet-a"]
  }

  expect_failures = [aws_db_subnet_group.this]
}

run "rejects_max_below_min" {
  command = plan

  variables {
    serverless_min_acu = 4
    serverless_max_acu = 2
  }

  expect_failures = [var.serverless_max_acu]
}

run "rejects_partial_engine_version" {
  command = plan

  variables {
    engine_version = "17"
  }

  expect_failures = [var.engine_version]
}
