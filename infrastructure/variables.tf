variable "aws_region" {
  description = "AWS region for the database and its network."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Prefix of the resource names; the cluster is named <project_name>-<stage>. Starts with a letter; lowercase letters, numbers and hyphens."
  type        = string
  default     = "aurora-pg"

  # RDS identifiers must start with a letter. 24 chars leaves room for "-<stage>-<suffix>".
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,22}[a-z0-9]$", var.project_name))
    error_message = "project_name must be 3-24 chars of lowercase letters, numbers and hyphens, starting with a letter."
  }
}

variable "database_name" {
  description = "Name of the database created in the cluster."
  type        = string
  default     = "app"

  validation {
    condition     = can(regex("^[a-z][a-z0-9_]{0,62}$", var.database_name))
    error_message = "database_name must start with a letter and contain only lowercase letters, numbers and underscores (max 63)."
  }
}

variable "master_username" {
  description = "Master user of the cluster. Its password is generated and rotated by RDS in Secrets Manager."
  type        = string
  default     = "dbadmin"

  validation {
    condition     = can(regex("^[a-z][a-z0-9_]{0,15}$", var.master_username)) && !contains(["postgres", "rdsadmin", "admin"], var.master_username)
    error_message = "master_username must be 1-16 chars, start with a letter, and not be a reserved name (postgres, rdsadmin, admin)."
  }
}

variable "allowed_cidr_blocks" {
  description = "Extra CIDR blocks allowed to reach PostgreSQL (port 5432), besides the cluster's own VPC. E.g. a peered VPC or VPN range."
  type        = list(string)
  default     = []
}

variable "allowed_security_group_ids" {
  description = "Security groups (in the cluster's VPC) allowed to reach PostgreSQL, e.g. your Lambda functions or a bastion."
  type        = list(string)
  default     = []
}

variable "disable_deletion_protection" {
  description = "Turn off the cluster's deletion protection, overriding stages[*].deletion_protection. Set only to tear a stage down."
  type        = bool
  default     = false
}

variable "stage" {
  description = "Stage to use instead of the workspace name. Meant for `terraform test`, which always runs in the default workspace; leave unset otherwise."
  type        = string
  default     = null
}

# Per-stage settings. The active stage is selected by the Terraform workspace name:
#   terraform workspace select development|staging|production
variable "stages" {
  description = "Settings for each deployment stage, keyed by Terraform workspace name."
  type = map(object({
    engine_version               = string # full version; upgrade development first. Major upgrades also change the parameter group family
    instance_class               = string # "db.serverless" (Serverless v2) or a provisioned class such as "db.r7g.large"
    instance_count               = number # 1 writer + (n-1) readers, spread over the availability zones
    serverless_min_acu           = number # 0 lets an idle cluster pause (no compute cost); ignored for provisioned classes
    serverless_max_acu           = number
    vpc_cidr                     = string # /16 to /20
    az_count                     = number # 2 or 3 availability zones (a DB subnet group needs at least 2)
    backup_retention_days        = number # 1 to 35
    deletion_protection          = bool   # RDS refuses to delete the cluster while this is on
    skip_final_snapshot          = bool   # false takes a snapshot named <cluster>-final on destroy
    performance_insights_enabled = bool
    monitoring_interval          = number # Enhanced Monitoring in seconds: 0 (off), 1, 5, 10, 15, 30, 60
    log_retention_days           = number # PostgreSQL logs in CloudWatch
    apply_immediately            = bool   # false waits for the maintenance window
  }))

  default = {
    # Cheapest: one Serverless v2 instance that pauses after 5 idle minutes.
    development = {
      engine_version               = "17.5"
      instance_class               = "db.serverless"
      instance_count               = 1
      serverless_min_acu           = 0
      serverless_max_acu           = 2
      vpc_cidr                     = "10.10.0.0/16"
      az_count                     = 2
      backup_retention_days        = 1
      deletion_protection          = false
      skip_final_snapshot          = true
      performance_insights_enabled = false
      monitoring_interval          = 0
      log_retention_days           = 7
      apply_immediately            = true
    }
    staging = {
      engine_version               = "17.5"
      instance_class               = "db.serverless"
      instance_count               = 1
      serverless_min_acu           = 0.5
      serverless_max_acu           = 4
      vpc_cidr                     = "10.20.0.0/16"
      az_count                     = 2
      backup_retention_days        = 7
      deletion_protection          = false
      skip_final_snapshot          = true
      performance_insights_enabled = true
      monitoring_interval          = 60
      log_retention_days           = 14
      apply_immediately            = true
    }
    # Writer + reader in different zones, so a zone failure fails over instead of going down.
    production = {
      engine_version               = "17.5"
      instance_class               = "db.serverless"
      instance_count               = 2
      serverless_min_acu           = 0.5
      serverless_max_acu           = 8
      vpc_cidr                     = "10.30.0.0/16"
      az_count                     = 3
      backup_retention_days        = 14
      deletion_protection          = true
      skip_final_snapshot          = false
      performance_insights_enabled = true
      monitoring_interval          = 60
      log_retention_days           = 30
      apply_immediately            = false
    }
  }
}
