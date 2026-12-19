# Example: one environment of the stack with Terragrunt.
#
#   cd examples/terragrunt/dev
#   terragrunt plan     # read it
#   terragrunt apply

include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "git::https://github.com/Dar-111001/basic-application-module.git?ref=v1.0.0"
}

inputs = {
  name = "myapp-dev"
  tags = { Project = "myapp", Environment = "dev" }

  budget_limit_usd    = 10
  budget_alert_emails = ["<YOUR_EMAIL>"]

  ecr_repositories = ["myapp-dev-api"]

  container_name = "api"
  container_port = 8080
  container_definitions = {
    api = {
      image = "<ACCOUNT_ID>.dkr.ecr.us-east-1.amazonaws.com/myapp-dev-api:latest"
      portMappings = [
        { name = "http", containerPort = 8080, hostPort = 8080, protocol = "tcp" }
      ]
      environment = [
        { name = "PORT", value = "8080" },
      ]
    }
  }

  health_check_path = "/health"
  min_tasks         = 1
  max_tasks         = 4

  db_connection_container     = "api"
  db_min_capacity             = 0
  db_max_capacity             = 2
  db_seconds_until_auto_pause = 600
}
