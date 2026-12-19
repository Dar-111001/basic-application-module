# A stack that grows when users arrive and shrinks to a small, predictable
# floor when they leave:
#
#   browser -> CloudFront --(default)--> private S3 bucket (static frontend)
#                      \---(/api/*)----> ALB -> ECS Fargate tasks -> Aurora Serverless v2
#                                                (auto scaling)       (pauses at 0 ACUs)
#
# Files:
#   network.tf   VPC, public + private subnets, no NAT gateway by default
#   frontend.tf  S3 bucket + CloudFront (Origin Access Control, /api/* to the ALB)
#   backend.tf   ECR repositories, ALB, ECS cluster and service with auto scaling
#   database.tf  Aurora Serverless v2 (min 0 ACUs, auto-pause)
#   budget.tf    Monthly AWS Budgets alert

data "aws_availability_zones" "available" {
  # Skip Local Zones and Wavelength zones, which can't host every service
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

data "aws_region" "current" {}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, var.az_count)

  tags = merge({ ManagedBy = "terraform" }, var.tags)

  create_frontend = var.create && var.create_frontend
  create_database = var.create && var.create_database

  alb_https_enabled = var.alb_certificate_arn != ""
  health_check_port = coalesce(var.health_check_port, var.container_port)
  separate_hc_port  = local.health_check_port != var.container_port

  enable_autoscaling = var.max_tasks > var.min_tasks

  db_port = var.db_engine == "aurora-postgresql" ? 5432 : 3306
}
