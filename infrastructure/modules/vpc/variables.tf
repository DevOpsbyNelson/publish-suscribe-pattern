variable "name" {
  description = "Name prefix for the network resources (e.g. \"aurora-pg-development\")."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block of the VPC, /16 to /20."
  type        = string

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && try(tonumber(split("/", var.vpc_cidr)[1]) >= 16 && tonumber(split("/", var.vpc_cidr)[1]) <= 20, false)
    error_message = "vpc_cidr must be a valid CIDR block between /16 and /20."
  }
}

variable "az_count" {
  description = "Number of availability zones to use. A DB subnet group needs at least 2."
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3 && floor(var.az_count) == var.az_count
    error_message = "az_count must be 2 or 3."
  }
}
