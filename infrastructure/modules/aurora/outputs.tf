output "cluster_identifier" {
  description = "Identifier of the cluster."
  value       = aws_rds_cluster.this.cluster_identifier
}

output "cluster_arn" {
  description = "ARN of the cluster."
  value       = aws_rds_cluster.this.arn
}

output "cluster_resource_id" {
  description = "Resource ID of the cluster, used in rds-db:connect IAM policies for IAM authentication."
  value       = aws_rds_cluster.this.cluster_resource_id
}

output "writer_endpoint" {
  description = "Read/write endpoint."
  value       = aws_rds_cluster.this.endpoint
}

output "reader_endpoint" {
  description = "Read-only endpoint, load-balanced over the readers."
  value       = aws_rds_cluster.this.reader_endpoint
}

output "port" {
  description = "PostgreSQL port."
  value       = aws_rds_cluster.this.port
}

output "database_name" {
  description = "Database created in the cluster."
  value       = aws_rds_cluster.this.database_name
}

output "master_username" {
  description = "Master user."
  value       = aws_rds_cluster.this.master_username
}

output "master_user_secret_arn" {
  description = "Secrets Manager secret with the master password."
  value       = aws_rds_cluster.this.master_user_secret[0].secret_arn
}

output "security_group_id" {
  description = "Security group of the cluster; reference it to allow more clients."
  value       = aws_security_group.this.id
}

output "kms_key_arn" {
  description = "KMS key that encrypts the cluster."
  value       = aws_kms_key.this.arn
}

output "instance_availability_zones" {
  description = "Zone of each instance, writer first."
  value       = aws_rds_cluster_instance.this[*].availability_zone
}

output "deletion_protection" {
  description = "Whether deletion protection is on."
  value       = aws_rds_cluster.this.deletion_protection
}
