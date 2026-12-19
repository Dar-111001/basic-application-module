# Offline checks with mocked AWS: `terraform init && terraform test`.
# No credentials needed and nothing is created.

mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["us-east-1a", "us-east-1b", "us-east-1c"]
    }
  }
  mock_data "aws_region" {
    defaults = {
      name   = "us-east-1"
      region = "us-east-1"
    }
  }
  mock_data "aws_partition" {
    defaults = {
      partition  = "aws"
      dns_suffix = "amazonaws.com"
    }
  }
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
  mock_resource "aws_rds_cluster" {
    defaults = {
      master_user_secret = [{ secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:rds-db", kms_key_id = "", secret_status = "active" }]
    }
  }
}

variables {
  name             = "demo-dev"
  ecr_repositories = ["demo-dev-api"]
  container_name   = "api"
  container_port   = 8080
  container_definitions = {
    api = {
      image        = "public.ecr.aws/docker/library/nginx:alpine"
      portMappings = [{ name = "http", containerPort = 8080, hostPort = 8080, protocol = "tcp" }]
      environment  = [{ name = "PORT", value = "8080" }]
    }
  }
  db_connection_container = "api"
  budget_alert_emails     = ["alerts@example.com"]
}

run "full_stack" {
  command = plan

  assert {
    condition     = length(module.vpc.public_subnets) == 2
    error_message = "Expected one public subnet per AZ"
  }

  assert {
    condition     = module.vpc.natgw_ids == []
    error_message = "No NAT gateway by default"
  }

  assert {
    condition     = length(aws_budgets_budget.monthly) == 1
    error_message = "Budget should be created when emails are set"
  }

  assert {
    condition     = local.enable_autoscaling
    error_message = "Auto scaling should be on when max_tasks > min_tasks"
  }

  assert {
    condition     = contains([for e in local.container_definitions["api"].environment : e.name], "DB_HOST")
    error_message = "DB settings should be injected into the api container"
  }
}

run "fixed_single_task_without_database" {
  command = plan

  variables {
    create_database                    = false
    min_tasks                          = 1
    max_tasks                          = 1
    deployment_minimum_healthy_percent = 0
    deployment_maximum_percent         = 100
    api_path_patterns                  = ["/api/*", "/_/*"]
  }

  assert {
    condition     = !local.enable_autoscaling
    error_message = "Auto scaling should be off when min_tasks == max_tasks"
  }

  assert {
    condition     = output.db_endpoint == null
    error_message = "No database expected"
  }
}

run "no_frontend_with_https" {
  command = plan

  variables {
    create_frontend     = false
    alb_certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/abc"
  }

  assert {
    condition     = output.frontend_bucket_name == null
    error_message = "No frontend bucket expected"
  }

  assert {
    condition     = contains(keys(local.listeners), "https")
    error_message = "HTTPS listener expected"
  }
}

run "everything_off" {
  command = plan

  variables {
    create = false
  }

  assert {
    condition     = output.app_url == null
    error_message = "Nothing should be created"
  }
}
