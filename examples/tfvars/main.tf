# Example: call the module from plain Terraform and set everything in
# terraform.tfvars.
#
#   terraform init
#   terraform plan -out=tfplan   # read it
#   terraform apply tfplan

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.71"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = var.tags
  }
}

module "app" {
  # From another repository use:
  # source = "git::https://github.com/Dar-111001/basic-application-module.git?ref=v1.0.0"
  source = "../.."

  name                = var.name
  tags                = var.tags
  budget_limit_usd    = var.budget_limit_usd
  budget_alert_emails = var.budget_alert_emails

  ecr_repositories = ["${var.name}-api"]

  container_name = "api"
  container_port = var.container_port
  container_definitions = {
    api = {
      image = var.api_image
      portMappings = [
        { name = "http", containerPort = var.container_port, hostPort = var.container_port, protocol = "tcp" }
      ]
      environment = [
        { name = "PORT", value = tostring(var.container_port) },
      ]
    }
  }

  health_check_path = "/health"
  min_tasks         = var.min_tasks
  max_tasks         = var.max_tasks

  # DB_HOST, DB_PORT, DB_NAME, DB_USERNAME, DB_PASSWORD go into the api container
  db_connection_container     = "api"
  db_min_capacity             = var.db_min_capacity
  db_max_capacity             = var.db_max_capacity
  db_seconds_until_auto_pause = var.db_seconds_until_auto_pause
}

output "app_url" {
  value = module.app.app_url
}

output "frontend_deploy_command" {
  value = module.app.frontend_deploy_command
}

output "ecr_repository_urls" {
  value = module.app.ecr_repository_urls
}
