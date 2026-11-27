# Unit tests for the GitHub Actions OIDC role. The AWS provider is mocked: no credentials needed,
# nothing is created. Run from aws_role/: terraform init -backend=false && terraform test

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }

  mock_resource "aws_iam_openid_connect_provider" {
    defaults = {
      arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
    }
  }

  mock_data "aws_iam_openid_connect_provider" {
    defaults = {
      arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
    }
  }
}

variables {
  github_repository = "example-org/aurora-pg"
  state_bucket_name = "aurora-pg-tfstate"
}

run "trust_is_limited_to_the_repository_environments" {
  assert {
    condition = (
      jsondecode(aws_iam_role.infrastructure.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"]
      == ["repo:example-org/aurora-pg:environment:development", "repo:example-org/aurora-pg:environment:staging", "repo:example-org/aurora-pg:environment:production"]
    )
    error_message = "Only the repository's environment jobs may assume the role."
  }

  assert {
    condition     = jsondecode(aws_iam_role.infrastructure.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    error_message = "The token audience must be STS."
  }
}

run "state_access_is_limited_to_workspaces" {
  assert {
    condition = one([
      for s in jsondecode(aws_iam_role_policy.infrastructure.policy).Statement : s.Resource if s.Sid == "TerraformStateObjects"
    ]) == "arn:aws:s3:::aurora-pg-tfstate/env:/*"
    error_message = "The role may only read and write the env:/ workspace states."
  }
}

run "iam_is_scoped_to_the_project" {
  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.infrastructure.policy).Statement :
      s.Resource == "arn:aws:iam::123456789012:role/aurora-pg-*"
      if contains(["MonitoringRole", "MonitoringRolePolicy", "PassMonitoringRole"], s.Sid)
    ])
    error_message = "IAM permissions must be limited to roles named <project_name>-*."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_iam_role_policy.infrastructure.policy).Statement : s.Condition.StringEquals["iam:PassedToService"] if s.Sid == "PassMonitoringRole"
    ]) == "monitoring.rds.amazonaws.com"
    error_message = "The role may only pass roles to RDS Enhanced Monitoring."
  }
}

run "existing_oidc_provider_is_reused" {
  variables {
    create_oidc_provider = false
  }

  assert {
    condition     = length(aws_iam_openid_connect_provider.github) == 0 && length(data.aws_iam_openid_connect_provider.github) == 1
    error_message = "create_oidc_provider = false must look up the existing provider instead of creating one."
  }
}

run "rejects_bad_repository" {
  command = plan

  variables {
    github_repository = "not-a-repo"
  }

  expect_failures = [var.github_repository]
}
