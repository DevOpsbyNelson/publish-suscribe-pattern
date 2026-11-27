output "stage" {
  description = "Deployment stage (Terraform workspace) these outputs belong to."
  value       = local.stage
}

output "cluster_identifier" {
  description = "Identifier of the Aurora cluster."
  value       = module.aurora.cluster_identifier
}

output "writer_endpoint" {
  description = "Endpoint of the writer instance (read/write)."
  value       = module.aurora.writer_endpoint
}

output "reader_endpoint" {
  description = "Load-balanced endpoint of the reader instances (the writer when there are none)."
  value       = module.aurora.reader_endpoint
}

output "port" {
  description = "PostgreSQL port."
  value       = module.aurora.port
}

output "database_name" {
  description = "Database created in the cluster."
  value       = module.aurora.database_name
}

output "master_username" {
  description = "Master user of the cluster."
  value       = module.aurora.master_username
}

output "master_user_secret_arn" {
  description = "Secrets Manager secret with the master user's password (managed and rotated by RDS)."
  value       = module.aurora.master_user_secret_arn
}

output "security_group_id" {
  description = "Security group of the cluster."
  value       = module.aurora.security_group_id
}

output "vpc_id" {
  description = "ID of the database VPC."
  value       = module.vpc.vpc_id
}

output "database_subnet_ids" {
  description = "Private subnets the cluster runs in."
  value       = module.vpc.database_subnet_ids
}

output "get_master_password" {
  description = "Command that prints the master password."
  value       = "aws secretsmanager get-secret-value --region ${var.aws_region} --secret-id '${module.aurora.master_user_secret_arn}' --query SecretString --output text"
}
