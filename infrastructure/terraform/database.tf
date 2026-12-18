resource "aws_db_subnet_group" "database" {
  name        = var.db_subnet_group.name
  description = var.db_subnet_group.description
  subnet_ids  = [for key in var.db_subnet_group.subnet_keys : aws_subnet.fleetops[key].id]
  tags        = var.db_subnet_group.tags
  lifecycle {
    prevent_destroy = true
    precondition {
      condition     = alltrue([for key in var.db_subnet_group.subnet_keys : var.subnets[key].classification == "private"])
      error_message = "The existing private RDS subnet group must reference inventoried private subnets."
    }
  }
}

resource "aws_db_instance" "database" {
  identifier                            = var.rds.identifier
  engine                                = "sqlserver-ex"
  engine_version                        = var.rds.engine_version
  instance_class                        = var.rds.instance_class
  license_model                         = var.rds.license_model
  port                                  = var.rds.port
  allocated_storage                     = var.rds.allocated_storage
  max_allocated_storage                 = var.rds.max_allocated_storage
  storage_type                          = var.rds.storage_type
  iops                                  = var.rds.iops
  storage_throughput                    = var.rds.storage_throughput
  storage_encrypted                     = var.rds.storage_encrypted
  kms_key_id                            = var.rds.kms_key_id
  multi_az                              = var.rds.multi_az
  availability_zone                     = var.rds.availability_zone
  publicly_accessible                   = false
  db_subnet_group_name                  = aws_db_subnet_group.database.name
  vpc_security_group_ids                = concat([aws_security_group.fleetops["rds"].id], var.rds.additional_security_group_ids)
  parameter_group_name                  = var.rds.parameter_group_name
  option_group_name                     = var.rds.option_group_name
  backup_retention_period               = var.rds.backup_retention_period
  backup_window                         = var.rds.backup_window
  maintenance_window                    = var.rds.maintenance_window
  auto_minor_version_upgrade            = var.rds.auto_minor_version_upgrade
  deletion_protection                   = var.rds.deletion_protection
  copy_tags_to_snapshot                 = var.rds.copy_tags_to_snapshot
  monitoring_interval                   = var.rds.monitoring_interval
  monitoring_role_arn                   = var.rds.monitoring_role_arn
  performance_insights_enabled          = var.rds.performance_insights_enabled
  performance_insights_kms_key_id       = var.rds.performance_insights_kms_key_id
  performance_insights_retention_period = var.rds.performance_insights_retention_period
  enabled_cloudwatch_logs_exports       = var.rds.enabled_cloudwatch_logs_exports
  character_set_name                    = var.rds.character_set_name
  timezone                              = var.rds.timezone
  tags                                  = var.rds.tags
  # Terraform operation safeguards, not assertions about existing AWS settings.
  apply_immediately           = false
  allow_major_version_upgrade = false
  skip_final_snapshot         = false
  lifecycle {
    prevent_destroy = true
    # Do not reset a password, username, or existing Secrets Manager arrangement on adoption.
    ignore_changes = [username, password, manage_master_user_password, master_user_secret_kms_key_id]
  }
}
