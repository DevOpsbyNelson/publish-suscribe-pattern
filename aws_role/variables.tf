variable "aws_region" {
  description = "Region of the Aurora clusters (IAM itself is global)."
  type        = string
  default     = "us-east-1"
}

variable "github_repository" {
  description = "GitHub repository allowed to assume the role, as \"owner/repo\"."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "github_repository must look like \"owner/repo\"."
  }
}

variable "github_environments" {
  description = "GitHub environments whose jobs may assume the role."
  type        = list(string)
  default     = ["development", "staging", "production"]

  validation {
    condition     = length(var.github_environments) > 0 && alltrue([for e in var.github_environments : can(regex("^[a-z0-9-]+$", e))])
    error_message = "github_environments must be a non-empty list of lowercase names (letters, numbers, hyphens)."
  }
}

variable "project_name" {
  description = "project_name of infrastructure/. Its resources are named <project_name>-<stage>..., which scopes the role's IAM and log permissions."
  type        = string
  default     = "aurora-pg"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,22}[a-z0-9]$", var.project_name))
    error_message = "project_name must match infrastructure/'s rules: 3-24 chars, lowercase, starting with a letter."
  }
}

variable "infrastructure_role_name" {
  description = "Name of the IAM role that runs Terraform in infrastructure/."
  type        = string
  default     = "github-actions-aurora-infrastructure"
}

variable "state_bucket_name" {
  description = "S3 bucket with infrastructure/'s Terraform state. The role may only use its env:/ workspace states."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.state_bucket_name))
    error_message = "state_bucket_name must be a valid S3 bucket name."
  }
}

variable "create_oidc_provider" {
  description = "Create the GitHub OIDC identity provider. Set to false when the account already has one (e.g. from the EKS project)."
  type        = bool
  default     = true
}

variable "max_session_duration" {
  description = "Maximum session length in seconds for the assumed role (3600-43200)."
  type        = number
  default     = 3600

  validation {
    condition     = var.max_session_duration >= 3600 && var.max_session_duration <= 43200
    error_message = "max_session_duration must be between 3600 and 43200 seconds."
  }
}
