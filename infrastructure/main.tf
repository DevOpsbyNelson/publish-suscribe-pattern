module "vpc" {
  source = "./modules/vpc"

  name     = local.name_prefix
  vpc_cidr = local.stage_settings.vpc_cidr
  az_count = local.stage_settings.az_count
}

module "aurora" {
  source = "./modules/aurora"

  name               = local.name_prefix
  vpc_id             = module.vpc.vpc_id
  subnet_ids         = module.vpc.database_subnet_ids
  availability_zones = module.vpc.availability_zones

  # Anything in the cluster's own VPC may connect (it still needs the credentials); add more here.
  allowed_cidr_blocks        = concat([module.vpc.vpc_cidr], var.allowed_cidr_blocks)
  allowed_security_group_ids = var.allowed_security_group_ids

  database_name   = var.database_name
  master_username = var.master_username

  engine_version     = local.stage_settings.engine_version
  instance_class     = local.stage_settings.instance_class
  instance_count     = local.stage_settings.instance_count
  serverless_min_acu = local.stage_settings.serverless_min_acu
  serverless_max_acu = local.stage_settings.serverless_max_acu

  backup_retention_days        = local.stage_settings.backup_retention_days
  deletion_protection          = !var.disable_deletion_protection && local.stage_settings.deletion_protection
  skip_final_snapshot          = local.stage_settings.skip_final_snapshot
  performance_insights_enabled = local.stage_settings.performance_insights_enabled
  monitoring_interval          = local.stage_settings.monitoring_interval
  log_retention_days           = local.stage_settings.log_retention_days
  apply_immediately            = local.stage_settings.apply_immediately

  depends_on = [terraform_data.stage_guard]
}
