# Aurora Serverless v2 that pauses itself.
#
# Capacity is measured in Aurora Capacity Units (about 2 GiB of memory plus
# matching CPU each), billed per second. With db_min_capacity = 0 the cluster
# pauses after db_seconds_until_auto_pause without connections and the
# compute charge drops to zero; storage is still billed.
#
# The first query after a pause waits for the wake-up: about 15 seconds, or
# 30+ seconds after more than a day. Things that keep it from pausing: a
# health check that queries the database, a connection pool that never closes
# idle connections, and RDS Proxy. This module creates none of them.
#
# The cluster lives in the private subnets and only the tasks may connect.
# RDS generates the master password and keeps it in Secrets Manager.

module "database" {
  source  = "terraform-aws-modules/rds-aurora/aws"
  version = "~> 10.4"

  create = local.create_database

  name           = var.name
  engine         = var.db_engine
  engine_mode    = "provisioned"
  engine_version = var.db_engine_version
  database_name  = var.db_name
  port           = local.db_port

  master_username             = var.db_master_username
  manage_master_user_password = true

  serverlessv2_scaling_configuration = {
    min_capacity             = var.db_min_capacity
    max_capacity             = var.db_max_capacity
    seconds_until_auto_pause = var.db_min_capacity == 0 ? var.db_seconds_until_auto_pause : null
  }

  instances = {
    one = {
      instance_class      = "db.serverless"
      publicly_accessible = false
    }
  }

  # ---- Network ----
  vpc_id                 = module.vpc.vpc_id
  create_db_subnet_group = true
  db_subnet_group_name   = var.name
  subnets                = module.vpc.private_subnets

  security_group_name = "${var.name}-db"
  security_group_ingress_rules = {
    tasks = {
      description                  = "Database port from the ECS tasks"
      from_port                    = local.db_port
      to_port                      = local.db_port
      ip_protocol                  = "tcp"
      referenced_security_group_id = module.ecs_service.security_group_id
    }
  }

  # ---- Lifecycle ----
  storage_encrypted       = true
  backup_retention_period = var.db_backup_retention_days
  deletion_protection     = var.db_deletion_protection
  skip_final_snapshot     = var.db_skip_final_snapshot
  apply_immediately       = true

  tags = local.tags
}
