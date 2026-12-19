# Backend: containers on ECS Fargate behind an Application Load Balancer.
#
# Fargate bills per second for the vCPU and memory a task requests. The ALB
# checks which tasks are healthy and spreads requests across them, and
# target-tracking auto scaling adds tasks when CPU (or requests per task)
# climbs and removes them when it drops, between min_tasks and max_tasks.

# -----------------------------------------------------------------------------
# Container registry
# -----------------------------------------------------------------------------

module "ecr" {
  source  = "terraform-aws-modules/ecr/aws"
  version = "~> 3.2"

  for_each = var.create ? toset(var.ecr_repositories) : toset([])

  repository_name                 = each.key
  repository_image_tag_mutability = var.ecr_image_tag_mutability
  repository_force_delete         = var.ecr_force_delete
  repository_image_scan_on_push   = true

  # Keep only the newest images so storage stays tiny
  repository_lifecycle_policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Keep the last ${var.ecr_keep_last_images} images"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = var.ecr_keep_last_images
        }
        action = { type = "expire" }
      }
    ]
  })

  tags = local.tags
}

# -----------------------------------------------------------------------------
# Application Load Balancer
# -----------------------------------------------------------------------------

# With a frontend, only CloudFront's origin-facing addresses may reach the ALB
data "aws_ec2_managed_prefix_list" "cloudfront" {
  count = local.create_frontend ? 1 : 0
  name  = "com.amazonaws.global.cloudfront.origin-facing"
}

locals {
  # What a listener does with a request that should reach the app
  forward_to_app = { target_group_key = "app" }

  # With a frontend, a listener only forwards requests that carry CloudFront's
  # secret header and answers 403 to the rest
  listener_default_forward = local.create_frontend ? null : local.forward_to_app
  listener_default_fixed = local.create_frontend ? {
    content_type = "text/plain"
    message_body = "Forbidden"
    status_code  = "403"
  } : null
  listener_rules = local.create_frontend ? {
    from-cloudfront = {
      priority = 1
      actions  = [{ forward = local.forward_to_app }]
      conditions = [{
        http_header = {
          http_header_name = local.origin_verify_header
          values           = [random_password.origin_verify[0].result]
        }
      }]
    }
  } : {}

  alb_ingress_source = local.create_frontend ? { prefix_list_id = data.aws_ec2_managed_prefix_list.cloudfront[0].id, cidr_ipv4 = null } : { prefix_list_id = null, cidr_ipv4 = var.alb_ingress_cidr }

  listeners = merge(
    {
      # Plain HTTP serves the app, or redirects to HTTPS when a certificate is set
      http = {
        port            = 80
        protocol        = "HTTP"
        forward         = local.alb_https_enabled ? null : local.listener_default_forward
        fixed_response  = local.alb_https_enabled ? null : local.listener_default_fixed
        rules           = local.alb_https_enabled ? {} : local.listener_rules
        certificate_arn = null
        ssl_policy      = null
        redirect = local.alb_https_enabled ? {
          port        = "443"
          protocol    = "HTTPS"
          status_code = "HTTP_301"
        } : null
      }
    },
    local.alb_https_enabled ? {
      https = {
        port            = 443
        protocol        = "HTTPS"
        forward         = local.listener_default_forward
        fixed_response  = local.listener_default_fixed
        rules           = local.listener_rules
        certificate_arn = var.alb_certificate_arn
        ssl_policy      = "ELBSecurityPolicy-TLS13-1-2-2021-06"
        redirect        = null
      }
    } : {},
  )
}

module "alb" {
  source  = "terraform-aws-modules/alb/aws"
  version = "~> 10.5"

  create = var.create

  name               = var.name
  load_balancer_type = "application"
  vpc_id             = module.vpc.vpc_id
  subnets            = module.vpc.public_subnets
  idle_timeout       = var.alb_idle_timeout

  enable_deletion_protection = var.alb_deletion_protection

  security_group_ingress_rules = merge(
    {
      http = {
        from_port      = 80
        to_port        = 80
        ip_protocol    = "tcp"
        prefix_list_id = local.alb_ingress_source.prefix_list_id
        cidr_ipv4      = local.alb_ingress_source.cidr_ipv4
      }
    },
    local.alb_https_enabled ? {
      https = {
        from_port      = 443
        to_port        = 443
        ip_protocol    = "tcp"
        prefix_list_id = local.alb_ingress_source.prefix_list_id
        cidr_ipv4      = local.alb_ingress_source.cidr_ipv4
      }
    } : {},
  )
  security_group_egress_rules = {
    vpc = {
      ip_protocol = "-1"
      cidr_ipv4   = var.vpc_cidr
    }
  }

  listeners = local.listeners

  target_groups = {
    app = {
      name_prefix          = "app-"
      protocol             = "HTTP"
      port                 = var.container_port
      target_type          = "ip" # Fargate tasks register by IP
      deregistration_delay = 10

      health_check = {
        enabled             = true
        path                = var.health_check_path
        port                = local.separate_hc_port ? tostring(local.health_check_port) : "traffic-port"
        protocol            = "HTTP"
        matcher             = "200"
        interval            = 30
        timeout             = 5
        healthy_threshold   = 2
        unhealthy_threshold = 3
      }

      # ECS registers the task IPs itself
      create_attachment = false
    }
  }

  tags = local.tags
}

# -----------------------------------------------------------------------------
# ECS cluster and service
# -----------------------------------------------------------------------------

module "ecs_cluster" {
  source  = "terraform-aws-modules/ecs/aws//modules/cluster"
  version = "~> 7.9"

  create = var.create

  name = var.name

  cluster_capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  setting = [
    {
      name  = "containerInsights"
      value = var.enable_container_insights ? "enabled" : "disabled"
    }
  ]

  cloudwatch_log_group_retention_in_days = var.log_retention_days

  tags = local.tags
}

locals {
  # Connection settings for var.db_connection_container
  db_secret_arn = try(module.database.cluster_master_user_secret[0].secret_arn, "")

  db_environment = [
    { name = "DB_HOST", value = try(module.database.cluster_endpoint, "") },
    { name = "DB_PORT", value = tostring(local.db_port) },
    { name = "DB_NAME", value = var.db_name },
    { name = "DB_ENGINE", value = var.db_engine },
    { name = "DB_CONNECT_TIMEOUT_SECONDS", value = tostring(var.db_connect_timeout_seconds) },
  ]
  db_secrets = [
    { name = "DB_USERNAME", valueFrom = "${local.db_secret_arn}:username::" },
    { name = "DB_PASSWORD", valueFrom = "${local.db_secret_arn}:password::" },
  ]
  inject_db = local.create_database && var.db_connection_container != ""

  container_definitions = {
    for name, def in var.container_definitions : name => merge(
      {
        essential                              = true
        readonlyRootFilesystem                 = false
        cloudwatch_log_group_retention_in_days = var.log_retention_days
      },
      def,
      local.inject_db && name == var.db_connection_container ? {
        environment = concat(try(def.environment, []), local.db_environment)
        secrets     = concat(try(def.secrets, []), local.db_secrets)
      } : {},
    )
  }

  autoscaling_policies = merge(
    var.autoscaling_cpu_target > 0 ? {
      cpu = {
        policy_type = "TargetTrackingScaling"
        target_tracking_scaling_policy_configuration = {
          predefined_metric_specification = {
            predefined_metric_type = "ECSServiceAverageCPUUtilization"
          }
          target_value       = var.autoscaling_cpu_target
          scale_in_cooldown  = 300
          scale_out_cooldown = 60
        }
      }
    } : {},
    var.autoscaling_requests_per_target > 0 ? {
      requests = {
        policy_type = "TargetTrackingScaling"
        target_tracking_scaling_policy_configuration = {
          predefined_metric_specification = {
            predefined_metric_type = "ALBRequestCountPerTarget"
            resource_label         = "${module.alb.arn_suffix}/${try(module.alb.target_groups["app"].arn_suffix, "")}"
          }
          target_value       = var.autoscaling_requests_per_target
          scale_in_cooldown  = 300
          scale_out_cooldown = 60
        }
      }
    } : {},
  )
}

module "ecs_service" {
  source  = "terraform-aws-modules/ecs/aws//modules/service"
  version = "~> 7.9"

  create = var.create

  name        = var.name
  cluster_arn = module.ecs_cluster.arn

  # ---- Task size and platform ----
  cpu    = var.task_cpu
  memory = var.task_memory
  runtime_platform = {
    cpu_architecture        = var.cpu_architecture
    operating_system_family = "LINUX"
  }

  capacity_provider_strategy = {
    main = {
      capacity_provider = var.use_fargate_spot ? "FARGATE_SPOT" : "FARGATE"
      weight            = 100
    }
  }

  # ---- Scaling ----
  desired_count            = var.min_tasks
  enable_autoscaling       = local.enable_autoscaling
  autoscaling_min_capacity = var.min_tasks
  autoscaling_max_capacity = var.max_tasks
  autoscaling_policies     = local.autoscaling_policies

  deployment_minimum_healthy_percent = var.deployment_minimum_healthy_percent
  deployment_maximum_percent         = var.deployment_maximum_percent
  deployment_circuit_breaker = {
    enable   = true
    rollback = true
  }
  health_check_grace_period_seconds = var.health_check_grace_period_seconds

  enable_execute_command = var.enable_execute_command

  # ---- Network ----
  subnet_ids       = local.task_subnet_ids
  assign_public_ip = local.task_assign_public_ip

  security_group_name = "${var.name}-task"
  security_group_ingress_rules = merge(
    {
      app = {
        description                  = "App port from the load balancer"
        from_port                    = var.container_port
        to_port                      = var.container_port
        ip_protocol                  = "tcp"
        referenced_security_group_id = module.alb.security_group_id
      }
    },
    local.separate_hc_port ? {
      health = {
        description                  = "Health check port from the load balancer"
        from_port                    = local.health_check_port
        to_port                      = local.health_check_port
        ip_protocol                  = "tcp"
        referenced_security_group_id = module.alb.security_group_id
      }
    } : {},
  )
  security_group_egress_rules = {
    all = {
      description = "Image pulls, AWS APIs, the database and outside APIs"
      ip_protocol = "-1"
      cidr_ipv4   = "0.0.0.0/0"
    }
  }

  load_balancer = {
    app = {
      target_group_arn = try(module.alb.target_groups["app"].arn, null)
      container_name   = var.container_name
      container_port   = var.container_port
    }
  }

  volume = var.volumes

  # ---- IAM ----
  task_exec_ssm_param_arns  = var.task_exec_ssm_param_arns
  task_exec_secret_arns     = concat(var.task_exec_secret_arns, local.inject_db ? [local.db_secret_arn] : [])
  tasks_iam_role_statements = var.task_iam_statements

  container_definitions = local.container_definitions

  tags = local.tags
}
