# Tests for the per-stage (workspace) wiring of the root configuration. The AWS provider is mocked.
# `terraform test` always runs in the default workspace, so runs select a stage through var.stage.
# Run from infrastructure/: terraform init -backend=false && terraform test

mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d"]
    }
  }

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

run "default_workspace_is_rejected" {
  command = plan

  expect_failures = [terraform_data.stage_guard]
}

run "unknown_stage_is_rejected" {
  command = plan

  variables {
    stage = "qa"
  }

  expect_failures = [terraform_data.stage_guard]
}

run "development" {
  variables {
    stage = "development"
  }

  assert {
    condition     = output.cluster_identifier == "aurora-pg-development" && output.stage == "development"
    error_message = "The cluster must be named after project and stage."
  }

  assert {
    condition     = length(module.aurora.instance_availability_zones) == 1 && length(output.database_subnet_ids) == 2
    error_message = "development must be one instance in a 2-zone network."
  }

  assert {
    condition     = local.stage_config.serverless_min_acu == 0 && !module.aurora.deletion_protection
    error_message = "development must be able to pause and be deleted."
  }
}

run "staging" {
  variables {
    stage = "staging"
  }

  assert {
    condition     = output.cluster_identifier == "aurora-pg-staging"
    error_message = "The cluster must be named after project and stage."
  }

  assert {
    condition     = local.stage_config.performance_insights_enabled && !module.aurora.deletion_protection
    error_message = "staging must have Performance Insights and allow deletion."
  }
}

run "production" {
  variables {
    stage = "production"
  }

  assert {
    condition     = output.cluster_identifier == "aurora-pg-production"
    error_message = "The cluster must be named after project and stage."
  }

  assert {
    condition     = length(toset(module.aurora.instance_availability_zones)) == 2
    error_message = "production must run a writer and a reader in different zones."
  }

  assert {
    condition     = module.aurora.deletion_protection && !local.stage_config.skip_final_snapshot
    error_message = "production must be protected and snapshotted on delete."
  }

  assert {
    condition     = local.stage_config.backup_retention_days >= 14
    error_message = "production must keep at least 14 days of backups."
  }
}

run "override_unlocks_production" {
  variables {
    stage                       = "production"
    disable_deletion_protection = true
  }

  assert {
    condition     = !module.aurora.deletion_protection
    error_message = "disable_deletion_protection must let the production cluster be deleted."
  }

  assert {
    condition     = local.stage_config.deletion_protection
    error_message = "The override must not change the stage's own setting."
  }
}

run "stages_share_one_engine_version" {
  command = plan

  variables {
    stage = "development"
  }

  # Upgrades go development -> staging -> production, so a temporary difference is fine; a
  # difference in the *major* version means staging no longer tests what production runs.
  assert {
    condition     = length(toset([for s in var.stages : split(".", s.engine_version)[0]])) == 1
    error_message = "All stages must run the same major PostgreSQL version."
  }
}

run "stage_networks_do_not_overlap" {
  command = plan

  variables {
    stage = "development"
  }

  assert {
    condition     = length(toset([for s in var.stages : s.vpc_cidr])) == length(var.stages)
    error_message = "Each stage needs its own VPC range, so the networks can be peered later."
  }
}

run "project_name_is_validated" {
  command = plan

  variables {
    stage        = "development"
    project_name = "1-Invalid_Name"
  }

  expect_failures = [var.project_name]
}

run "reserved_master_username_is_rejected" {
  command = plan

  variables {
    stage           = "development"
    master_username = "postgres"
  }

  expect_failures = [var.master_username]
}
