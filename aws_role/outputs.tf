output "infrastructure_role_arn" {
  description = "Store as the AWS_INFRA_ROLE_ARN repository secret."
  value       = aws_iam_role.infrastructure.arn
}

output "oidc_provider_arn" {
  description = "GitHub OIDC identity provider used by the role."
  value       = local.oidc_provider_arn
}
