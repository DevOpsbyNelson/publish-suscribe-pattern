variable "name" {
  description = "Cluster identifier and name prefix of its resources (e.g. \"aurora-pg-development\")."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,49}[a-z0-9]$", var.name)) && !strcontains(var.name, "--")
    error_message = "name must start with a letter, contain only lowercase letters, numbers and single hyphens, and be at most 51 chars."
  }
}

variable "vpc_id" {
  description = "VPC of the cluster."
  type        = string
}

variable "subnet_ids" {
  description = "Private subnets of the DB subnet group, in at least 2 availability zones."
  type        = list(string)
}

variable "availability_zones" {
  description = "Zones of subnet_ids; the instances are spread over them in order."
  type        = list(string)

  validation {
    condition     = length(var.availability_zones) >= 1
    error_message = "availability_zones must not be empty."
  }
}

variable "allowed_cidr_blocks" {
  description = "CIDR blocks allowed to connect to PostgreSQL."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.allowed_cidr_blocks : can(cidrhost(c, 0)) && c != "0.0.0.0/0"])
    error_message = "allowed_cidr_blocks must be valid CIDR blocks, and 0.0.0.0/0 is not allowed."
  }
}

variable "allowed_security_group_ids" {
  description = "Security groups allowed to connect to PostgreSQL."
  type        = list(string)
  default     = []
}

variable "port" {
  description = "PostgreSQL port."
  type        = number
  default     = 5432
}

variable "database_name" {
  description = "Database created in the cluster."
  type        = string
}

variable "master_username" {
  description = "Master user; its password is managed by RDS in Secrets Manager."
  type        = string
}

variable "engine_version" {
  description = "Full Aurora PostgreSQL version, e.g. \"17.5\". List them with: aws rds describe-db-engine-versions --engine aurora-postgresql --query 'DBEngineVersions[].EngineVersion'"
  type        = string

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+$", var.engine_version))
    error_message = "engine_version must be a full version such as \"17.5\"."
  }
}

variable "instance_class" {
  description = "\"db.serverless\" for Aurora Serverless v2, or a provisioned class such as \"db.r7g.large\"."
  type        = string

  validation {
    condition     = startswith(var.instance_class, "db.")
    error_message = "instance_class must start with \"db.\"."
  }
}

variable "instance_count" {
  description = "Number of instances: 1 writer + (instance_count - 1) readers."
  type        = number

  validation {
    condition     = var.instance_count >= 1 && var.instance_count <= 15 && floor(var.instance_count) == var.instance_count
    error_message = "instance_count must be a whole number from 1 to 15."
  }
}

variable "serverless_min_acu" {
  description = "Minimum Aurora Capacity Units (Serverless v2). 0 lets an idle cluster pause."
  type        = number
  default     = 0.5

  validation {
    condition     = var.serverless_min_acu >= 0 && var.serverless_min_acu <= 256 && floor(var.serverless_min_acu * 2) == var.serverless_min_acu * 2
    error_message = "serverless_min_acu must be 0 to 256 in steps of 0.5."
  }
}

variable "serverless_max_acu" {
  description = "Maximum Aurora Capacity Units (Serverless v2)."
  type        = number
  default     = 4

  validation {
    condition     = var.serverless_max_acu >= 1 && var.serverless_max_acu <= 256 && floor(var.serverless_max_acu * 2) == var.serverless_max_acu * 2
    error_message = "serverless_max_acu must be 1 to 256 in steps of 0.5."
  }

  validation {
    condition     = var.serverless_max_acu >= var.serverless_min_acu
    error_message = "serverless_max_acu must be at least serverless_min_acu."
  }
}

variable "seconds_until_auto_pause" {
  description = "Idle time before a cluster with serverless_min_acu = 0 pauses (300-86400)."
  type        = number
  default     = 300

  validation {
    condition     = var.seconds_until_auto_pause >= 300 && var.seconds_until_auto_pause <= 86400
    error_message = "seconds_until_auto_pause must be between 300 and 86400."
  }
}

variable "backup_retention_days" {
  description = "Days to keep automated backups (1-35)."
  type        = number
  default     = 7

  validation {
    condition     = var.backup_retention_days >= 1 && var.backup_retention_days <= 35
    error_message = "backup_retention_days must be between 1 and 35."
  }
}

variable "preferred_backup_window" {
  description = "Daily backup window in UTC (hh24:mi-hh24:mi). Must not overlap the maintenance window."
  type        = string
  default     = "03:00-04:00"
}

variable "preferred_maintenance_window" {
  description = "Weekly maintenance window in UTC (ddd:hh24:mi-ddd:hh24:mi)."
  type        = string
  default     = "sun:05:00-sun:06:00"
}

variable "deletion_protection" {
  description = "RDS refuses to delete the cluster while this is on."
  type        = bool
  default     = true
}

variable "skip_final_snapshot" {
  description = "Delete without a final snapshot. When false the snapshot is named <name>-final."
  type        = bool
  default     = false
}

variable "performance_insights_enabled" {
  description = "Turn on Performance Insights (7 days retention, free tier)."
  type        = bool
  default     = false
}

variable "monitoring_interval" {
  description = "Enhanced Monitoring interval in seconds; 0 turns it off."
  type        = number
  default     = 0

  validation {
    condition     = contains([0, 1, 5, 10, 15, 30, 60], var.monitoring_interval)
    error_message = "monitoring_interval must be one of 0, 1, 5, 10, 15, 30, 60."
  }
}

variable "log_retention_days" {
  description = "Days to keep the PostgreSQL logs in CloudWatch."
  type        = number
  default     = 7

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a value CloudWatch accepts (1, 3, 5, 7, 14, 30, 60, 90, ...)."
  }
}

variable "log_min_duration_statement_ms" {
  description = "Log statements that run longer than this many milliseconds; -1 turns it off."
  type        = number
  default     = 1000
}

variable "apply_immediately" {
  description = "Apply changes now instead of in the next maintenance window."
  type        = bool
  default     = false
}

variable "kms_deletion_window_days" {
  description = "Days before a deleted KMS key is really gone (7-30)."
  type        = number
  default     = 7
}
