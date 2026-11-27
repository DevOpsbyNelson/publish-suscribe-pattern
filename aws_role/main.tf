data "aws_caller_identity" "current" {}

locals {
  github_oidc_host = "token.actions.githubusercontent.com"
  account_id       = data.aws_caller_identity.current.account_id

  oidc_provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn

  # GitHub puts "repo:<owner>/<repo>:environment:<name>" in the token's sub claim for jobs that use
  # `environment:`, so only those jobs can assume the role.
  allowed_subjects = [for env in var.github_environments : "repo:${var.github_repository}:environment:${env}"]

  # Names that infrastructure/ gives its resources: <project_name>-<stage>...
  name_pattern     = "${var.project_name}-*"
  state_bucket_arn = "arn:aws:s3:::${var.state_bucket_name}"
  region_condition = { StringEquals = { "aws:RequestedRegion" = var.aws_region } }
}

# One GitHub OIDC provider per AWS account. With create_oidc_provider = false the existing one is used.
resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 1 : 0

  url            = "https://${local.github_oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 0 : 1

  url = "https://${local.github_oidc_host}"
}

resource "aws_iam_role" "infrastructure" {
  name                 = var.infrastructure_role_name
  description          = "Assumed by GitHub Actions (${var.github_repository}) via OIDC to run Terraform in infrastructure/."
  max_session_duration = var.max_session_duration

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "GitHubActionsOIDC"
      Effect    = "Allow"
      Principal = { Federated = local.oidc_provider_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${local.github_oidc_host}:aud" = "sts.amazonaws.com"
          "${local.github_oidc_host}:sub" = local.allowed_subjects
        }
      }
    }]
  })
}

# What infrastructure/ creates: a VPC, an Aurora cluster with its instances, parameter and subnet
# groups, a KMS key, a log group and the Enhanced Monitoring role. IAM is limited to roles named
# <project_name>-* with the RDS monitoring policy only. Treat the role as highly privileged and
# keep the GitHub environments protected.
resource "aws_iam_role_policy" "infrastructure" {
  name = "${var.project_name}-infrastructure"
  role = aws_iam_role.infrastructure.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "TerraformStateList"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = local.state_bucket_arn
      },
      {
        # One state per workspace (env:/<stage>/...) and its lock file.
        Sid      = "TerraformStateObjects"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${local.state_bucket_arn}/env:/*"
      },
      {
        Sid       = "Network"
        Effect    = "Allow"
        Action    = ["ec2:*"]
        Resource  = "*"
        Condition = local.region_condition
      },
      {
        Sid       = "Aurora"
        Effect    = "Allow"
        Action    = ["rds:*"]
        Resource  = "*"
        Condition = local.region_condition
      },
      {
        # Manage the key that encrypts the cluster; Create/Decrypt/GenerateDataKey are needed when
        # RDS and Secrets Manager use it on the caller's behalf (storage and the master secret).
        Sid    = "ClusterKey"
        Effect = "Allow"
        Action = [
          "kms:CreateAlias",
          "kms:CreateGrant",
          "kms:CreateKey",
          "kms:Decrypt",
          "kms:DeleteAlias",
          "kms:DescribeKey",
          "kms:EnableKeyRotation",
          "kms:GenerateDataKey",
          "kms:GetKeyPolicy",
          "kms:GetKeyRotationStatus",
          "kms:ListAliases",
          "kms:ListResourceTags",
          "kms:PutKeyPolicy",
          "kms:ScheduleKeyDeletion",
          "kms:TagResource",
          "kms:UntagResource",
          "kms:UpdateAlias",
        ]
        Resource  = "*"
        Condition = local.region_condition
      },
      {
        # RDS creates, rotates and deletes the master password secret (rds!cluster-...) as the caller.
        Sid    = "MasterUserSecret"
        Effect = "Allow"
        Action = [
          "secretsmanager:CreateSecret",
          "secretsmanager:DeleteSecret",
          "secretsmanager:DescribeSecret",
          "secretsmanager:PutSecretValue",
          "secretsmanager:RotateSecret",
          "secretsmanager:TagResource",
          "secretsmanager:UpdateSecret",
        ]
        Resource = "arn:aws:secretsmanager:${var.aws_region}:${local.account_id}:secret:rds!*"
      },
      {
        Sid      = "PostgresLogs"
        Effect   = "Allow"
        Action   = ["logs:*"]
        Resource = "arn:aws:logs:${var.aws_region}:${local.account_id}:log-group:/aws/rds/cluster/${local.name_pattern}"
      },
      {
        Sid      = "PostgresLogsRead"
        Effect   = "Allow"
        Action   = ["logs:DescribeLogGroups"]
        Resource = "*"
      },
      {
        Sid    = "MonitoringRole"
        Effect = "Allow"
        Action = [
          "iam:CreateRole",
          "iam:DeleteRole",
          "iam:GetRole",
          "iam:ListAttachedRolePolicies",
          "iam:ListInstanceProfilesForRole",
          "iam:ListRolePolicies",
          "iam:TagRole",
          "iam:UntagRole",
          "iam:UpdateAssumeRolePolicy",
        ]
        Resource = "arn:aws:iam::${local.account_id}:role/${local.name_pattern}"
      },
      {
        Sid       = "MonitoringRolePolicy"
        Effect    = "Allow"
        Action    = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
        Resource  = "arn:aws:iam::${local.account_id}:role/${local.name_pattern}"
        Condition = { ArnEquals = { "iam:PolicyARN" = "arn:aws:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole" } }
      },
      {
        Sid       = "PassMonitoringRole"
        Effect    = "Allow"
        Action    = ["iam:PassRole"]
        Resource  = "arn:aws:iam::${local.account_id}:role/${local.name_pattern}"
        Condition = { StringEquals = { "iam:PassedToService" = "monitoring.rds.amazonaws.com" } }
      },
      {
        Sid       = "ServiceLinkedRole"
        Effect    = "Allow"
        Action    = ["iam:CreateServiceLinkedRole"]
        Resource  = "*"
        Condition = { StringEquals = { "iam:AWSServiceName" = "rds.amazonaws.com" } }
      },
    ]
  })
}
