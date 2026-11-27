locals {
  serverless    = var.instance_class == "db.serverless"
  engine_major  = split(".", var.engine_version)[0]
  engine_family = "aurora-postgresql${local.engine_major}"
  log_group     = "/aws/rds/cluster/${var.name}/postgresql"

  # Instance 0 is the first writer; the others are readers. Each goes to the next zone in turn, so
  # with 2+ instances a zone failure fails over to a reader in another zone.
  instance_azs = [for i in range(var.instance_count) : var.availability_zones[i % length(var.availability_zones)]]
}

# --- Encryption -------------------------------------------------------------------------------

# Encrypts the cluster storage, snapshots, Performance Insights and the master password secret.
resource "aws_kms_key" "this" {
  description             = "Aurora PostgreSQL ${var.name}"
  enable_key_rotation     = true
  deletion_window_in_days = var.kms_deletion_window_days
}

resource "aws_kms_alias" "this" {
  name          = "alias/${var.name}-aurora"
  target_key_id = aws_kms_key.this.key_id
}

# --- Network ----------------------------------------------------------------------------------

resource "aws_db_subnet_group" "this" {
  name        = var.name
  description = "Aurora PostgreSQL ${var.name}"
  subnet_ids  = var.subnet_ids

  lifecycle {
    precondition {
      condition     = length(var.subnet_ids) >= 2
      error_message = "A DB subnet group needs subnets in at least 2 availability zones."
    }
  }
}

# Only PostgreSQL in, from the listed CIDRs and security groups. No egress rules: the database
# doesn't open connections of its own.
resource "aws_security_group" "this" {
  name        = "${var.name}-aurora"
  description = "Aurora PostgreSQL ${var.name}"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-aurora" }
}

resource "aws_vpc_security_group_ingress_rule" "cidr" {
  for_each = toset(var.allowed_cidr_blocks)

  security_group_id = aws_security_group.this.id
  description       = "PostgreSQL from ${each.value}"
  ip_protocol       = "tcp"
  from_port         = var.port
  to_port           = var.port
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_ingress_rule" "security_group" {
  for_each = toset(var.allowed_security_group_ids)

  security_group_id            = aws_security_group.this.id
  description                  = "PostgreSQL from ${each.value}"
  ip_protocol                  = "tcp"
  from_port                    = var.port
  to_port                      = var.port
  referenced_security_group_id = each.value
}

# --- Parameters -------------------------------------------------------------------------------

resource "aws_rds_cluster_parameter_group" "this" {
  name        = "${var.name}-${local.engine_family}"
  family      = local.engine_family
  description = "Aurora PostgreSQL ${var.name}"

  # Clients must use TLS.
  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }

  # Log schema changes and slow statements.
  parameter {
    name  = "log_statement"
    value = "ddl"
  }

  parameter {
    name  = "log_min_duration_statement"
    value = tostring(var.log_min_duration_statement_ms)
  }

  # A major upgrade changes the family, so the new group must exist before the old one goes.
  lifecycle {
    create_before_destroy = true
  }
}

# --- Logs and monitoring ----------------------------------------------------------------------

# Created by Terraform (not by RDS on first log line) so its retention is managed and it is deleted
# with the cluster.
resource "aws_cloudwatch_log_group" "postgresql" {
  name              = local.log_group
  retention_in_days = var.log_retention_days
}

resource "aws_iam_role" "monitoring" {
  count = var.monitoring_interval > 0 ? 1 : 0

  name = "${var.name}-rds-monitoring"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "monitoring.rds.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "monitoring" {
  count = var.monitoring_interval > 0 ? 1 : 0

  role       = aws_iam_role.monitoring[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}

# --- Cluster ----------------------------------------------------------------------------------

resource "aws_rds_cluster" "this" {
  cluster_identifier = var.name
  engine             = "aurora-postgresql"
  engine_mode        = "provisioned" # also for Serverless v2
  engine_version     = var.engine_version
  port               = var.port

  database_name   = var.database_name
  master_username = var.master_username
  # RDS generates the password, stores it in Secrets Manager and rotates it: it never appears in
  # the Terraform state or plan.
  manage_master_user_password         = true
  master_user_secret_kms_key_id       = aws_kms_key.this.arn
  iam_database_authentication_enabled = true

  db_subnet_group_name            = aws_db_subnet_group.this.name
  vpc_security_group_ids          = [aws_security_group.this.id]
  db_cluster_parameter_group_name = aws_rds_cluster_parameter_group.this.name

  storage_encrypted = true
  kms_key_id        = aws_kms_key.this.arn

  backup_retention_period      = var.backup_retention_days
  preferred_backup_window      = var.preferred_backup_window
  preferred_maintenance_window = var.preferred_maintenance_window
  copy_tags_to_snapshot        = true
  deletion_protection          = var.deletion_protection
  skip_final_snapshot          = var.skip_final_snapshot
  final_snapshot_identifier    = var.skip_final_snapshot ? null : "${var.name}-final"

  enabled_cloudwatch_logs_exports = ["postgresql"]
  apply_immediately               = var.apply_immediately

  # Engine upgrades happen through engine_version in code, development first.
  allow_major_version_upgrade = false

  dynamic "serverlessv2_scaling_configuration" {
    for_each = local.serverless ? [1] : []

    content {
      min_capacity = var.serverless_min_acu
      max_capacity = var.serverless_max_acu
      # Only valid (and required) when the cluster may pause at 0 ACU.
      seconds_until_auto_pause = var.serverless_min_acu == 0 ? var.seconds_until_auto_pause : null
    }
  }

  depends_on = [aws_cloudwatch_log_group.postgresql]
}

resource "aws_rds_cluster_instance" "this" {
  count = var.instance_count

  identifier         = "${var.name}-${count.index + 1}"
  cluster_identifier = aws_rds_cluster.this.id
  engine             = aws_rds_cluster.this.engine
  engine_version     = aws_rds_cluster.this.engine_version
  instance_class     = var.instance_class
  availability_zone  = local.instance_azs[count.index]

  db_subnet_group_name = aws_db_subnet_group.this.name
  publicly_accessible  = false

  # Minor versions also change through engine_version, so a plan never tries to undo an upgrade
  # that AWS applied by itself.
  auto_minor_version_upgrade = false

  performance_insights_enabled          = var.performance_insights_enabled
  performance_insights_kms_key_id       = var.performance_insights_enabled ? aws_kms_key.this.arn : null
  performance_insights_retention_period = var.performance_insights_enabled ? 7 : null # 7 days is free

  monitoring_interval = var.monitoring_interval
  monitoring_role_arn = var.monitoring_interval > 0 ? aws_iam_role.monitoring[0].arn : null

  copy_tags_to_snapshot = true
  apply_immediately     = var.apply_immediately

  depends_on = [aws_iam_role_policy_attachment.monitoring]
}
