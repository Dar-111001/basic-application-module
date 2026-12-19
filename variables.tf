# -----------------------------------------------------------------------------
# General
# -----------------------------------------------------------------------------

variable "create" {
  description = "Set to false to delete every resource of this module on the next apply (handy between demos). true creates or keeps them."
  type        = bool
  default     = true
}

variable "name" {
  description = "Prefix for every resource name, e.g. myapp-dev. Lowercase letters, digits and dashes."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,23}$", var.name))
    error_message = "name must be 2-24 lowercase letters, digits or dashes, starting with a letter."
  }
}

variable "tags" {
  description = "Tags added to every resource that supports them."
  type        = map(string)
  default     = {}
}

# -----------------------------------------------------------------------------
# Budget alert (step 1 of the build: protect yourself from surprise bills)
# -----------------------------------------------------------------------------

variable "budget_limit_usd" {
  description = "Monthly budget in USD for the whole account. An email goes out at 80% of actual spend and at 100% of forecasted spend."
  type        = number
  default     = 10
}

variable "budget_alert_emails" {
  description = "Emails that receive the budget alerts. Leave empty to skip creating the budget."
  type        = list(string)
  default     = []
}

# -----------------------------------------------------------------------------
# Network
# -----------------------------------------------------------------------------

variable "vpc_cidr" {
  description = "IP range of the VPC. Public and private /24 subnets are carved out of it."
  type        = string
  default     = "10.0.0.0/16"
}

variable "az_count" {
  description = "How many Availability Zones to use. The load balancer and Aurora need at least 2."
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "az_count must be 2 or 3."
  }
}

variable "enable_nat_gateway" {
  description = "Run the tasks in private subnets behind a single NAT gateway. Off by default: a NAT gateway is billed every hour and can cost more than the rest of the stack. When off, tasks run in public subnets with a public IP, and only the load balancer can reach them."
  type        = bool
  default     = false
}

# -----------------------------------------------------------------------------
# Frontend: private S3 bucket + CloudFront
# -----------------------------------------------------------------------------

variable "create_frontend" {
  description = "Create the S3 bucket and CloudFront distribution for the static frontend. When false, the load balancer is the public entry point."
  type        = bool
  default     = true
}

variable "frontend_aliases" {
  description = "Custom domain names for CloudFront, e.g. [\"app.example.com\"]. Needs frontend_certificate_arn."
  type        = list(string)
  default     = []
}

variable "frontend_certificate_arn" {
  description = "ACM certificate for frontend_aliases. Must be in us-east-1 (a CloudFront requirement). Leave empty to use the free *.cloudfront.net certificate."
  type        = string
  default     = ""

  validation {
    condition     = var.frontend_certificate_arn == "" || can(regex("^arn:aws:acm:us-east-1:", var.frontend_certificate_arn))
    error_message = "frontend_certificate_arn must be an ACM certificate in us-east-1."
  }
}

variable "frontend_price_class" {
  description = "CloudFront price class: PriceClass_100 (North America + Europe, cheapest), PriceClass_200 or PriceClass_All."
  type        = string
  default     = "PriceClass_100"
}

variable "frontend_spa_routing" {
  description = "Rewrite paths without a file extension to /index.html, so client-side routes (React Router, Vue Router) work on refresh."
  type        = bool
  default     = true
}

variable "api_path_patterns" {
  description = "Paths CloudFront sends to the load balancer instead of S3. Same domain for both means no CORS."
  type        = list(string)
  default     = ["/api/*"]
}

variable "frontend_bucket_force_destroy" {
  description = "Let Terraform delete the frontend bucket even if it still holds files."
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# Container images
# -----------------------------------------------------------------------------

variable "ecr_repositories" {
  description = "Names of the ECR repositories to create, e.g. [\"myapp-api\"]. Empty creates none (bring your own images)."
  type        = list(string)
  default     = []
}

variable "ecr_force_delete" {
  description = "Let Terraform delete the ECR repositories even when they still hold images."
  type        = bool
  default     = true
}

variable "ecr_image_tag_mutability" {
  description = "MUTABLE lets you push the same tag (e.g. latest) again; IMMUTABLE forces a new tag for every build."
  type        = string
  default     = "MUTABLE"
}

variable "ecr_keep_last_images" {
  description = "How many images each ECR repository keeps; older ones are expired automatically."
  type        = number
  default     = 10
}

# -----------------------------------------------------------------------------
# Backend: ECS Fargate service behind an Application Load Balancer
# -----------------------------------------------------------------------------

variable "container_definitions" {
  description = "Containers of the task, keyed by container name, in the format of the terraform-aws-modules/ecs service module (image, portMappings, environment, secrets, healthCheck, ...). Containers in one task share localhost."
  type        = any
}

variable "container_name" {
  description = "The container the load balancer sends traffic to."
  type        = string
}

variable "container_port" {
  description = "The port that container listens on."
  type        = number
}

variable "health_check_path" {
  description = "Path the load balancer checks on every task. Keep it away from the database, or Aurora never sees a quiet period and never pauses."
  type        = string
  default     = "/health"
}

variable "health_check_port" {
  description = "Port of the health check. null uses container_port."
  type        = number
  default     = null
}

variable "task_cpu" {
  description = "CPU units for the task. 256 = 0.25 vCPU."
  type        = number
  default     = 256
}

variable "task_memory" {
  description = "Memory for the task in MiB. Must be a valid Fargate pairing with task_cpu."
  type        = number
  default     = 512
}

variable "cpu_architecture" {
  description = "ARM64 (Graviton, about 20% cheaper; images must be built for arm64) or X86_64."
  type        = string
  default     = "ARM64"

  validation {
    condition     = contains(["ARM64", "X86_64"], var.cpu_architecture)
    error_message = "cpu_architecture must be ARM64 or X86_64."
  }
}

variable "use_fargate_spot" {
  description = "Run tasks on Fargate Spot (up to about 70% cheaper, but AWS can stop a task with two minutes notice)."
  type        = bool
  default     = false
}

variable "min_tasks" {
  description = "Tasks that always run. Keep at least 1: with 0 tasks the load balancer has nowhere to send the first request, so it fails instead of waking anything up."
  type        = number
  default     = 1

  validation {
    condition     = var.min_tasks >= 1
    error_message = "min_tasks must be at least 1."
  }
}

variable "max_tasks" {
  description = "Upper limit for auto scaling, so a bug or a spike can't scale the bill without limit. Equal to min_tasks turns auto scaling off."
  type        = number
  default     = 4
}

variable "autoscaling_cpu_target" {
  description = "Target average CPU (%) for target-tracking auto scaling. 0 disables the CPU policy."
  type        = number
  default     = 60
}

variable "autoscaling_requests_per_target" {
  description = "Target requests per task per minute (ALBRequestCountPerTarget). 0 disables the request policy."
  type        = number
  default     = 0
}

variable "deployment_minimum_healthy_percent" {
  description = "Lower bound of running tasks during a deploy. Set 0 for apps that must never run two copies at once (e.g. SQLite)."
  type        = number
  default     = 100
}

variable "deployment_maximum_percent" {
  description = "Upper bound of running tasks during a deploy. Set 100 together with a minimum of 0 to stop the old task before starting the new one."
  type        = number
  default     = 200
}

variable "health_check_grace_period_seconds" {
  description = "Seconds to ignore failing load balancer health checks after a task starts."
  type        = number
  default     = 60
}

variable "volumes" {
  description = "Task volumes (e.g. EFS), in the format of the ecs service module's `volume` input. Mount them with mountPoints in container_definitions."
  type        = any
  default     = null
}

variable "task_exec_ssm_param_arns" {
  description = "SSM parameters the task execution role may read, for `secrets` in container_definitions."
  type        = list(string)
  default     = []
}

variable "task_exec_secret_arns" {
  description = "Secrets Manager secrets the task execution role may read, for `secrets` in container_definitions. The database secret is added automatically."
  type        = list(string)
  default     = []
}

variable "task_iam_statements" {
  description = "Extra IAM statements for the task role (what your code may do in AWS), in the format of the ecs service module's `tasks_iam_role_statements`."
  type        = any
  default     = null
}

variable "enable_execute_command" {
  description = "Allow `aws ecs execute-command` to open a shell in running containers."
  type        = bool
  default     = false
}

variable "enable_container_insights" {
  description = "Turn on CloudWatch Container Insights (billed per metric)."
  type        = bool
  default     = false
}

variable "log_retention_days" {
  description = "Days CloudWatch keeps container logs."
  type        = number
  default     = 14
}

# -----------------------------------------------------------------------------
# Load balancer
# -----------------------------------------------------------------------------

variable "alb_certificate_arn" {
  description = "ACM certificate (same region as the stack) for an HTTPS listener on the load balancer. With a frontend, also set alb_domain_name so CloudFront talks HTTPS to it."
  type        = string
  default     = ""
}

variable "alb_domain_name" {
  description = "Domain name that points at the load balancer and matches alb_certificate_arn. With a frontend, CloudFront then reaches the load balancer over HTTPS on this name."
  type        = string
  default     = ""
}

variable "alb_ingress_cidr" {
  description = "Who may reach the load balancer when there is no frontend. With a frontend, only CloudFront may reach it."
  type        = string
  default     = "0.0.0.0/0"
}

variable "alb_idle_timeout" {
  description = "Seconds a connection may stay idle. Keep it above the database wake-up time (about 15-30 seconds)."
  type        = number
  default     = 60
}

variable "alb_deletion_protection" {
  description = "Stop the load balancer from being deleted (also blocks `terraform destroy`)."
  type        = bool
  default     = false
}

# -----------------------------------------------------------------------------
# Database: Aurora Serverless v2 that pauses itself
# -----------------------------------------------------------------------------

variable "create_database" {
  description = "Create an Aurora Serverless v2 cluster."
  type        = bool
  default     = true
}

variable "db_engine" {
  description = "aurora-postgresql or aurora-mysql."
  type        = string
  default     = "aurora-postgresql"

  validation {
    condition     = contains(["aurora-postgresql", "aurora-mysql"], var.db_engine)
    error_message = "db_engine must be aurora-postgresql or aurora-mysql."
  }
}

variable "db_engine_version" {
  description = "Engine version. Pausing at 0 ACUs needs Aurora PostgreSQL 13.15, 14.12, 15.7, 16.3 or later, or Aurora MySQL 3.08.0 or later."
  type        = string
  default     = "16.6"
}

variable "db_name" {
  description = "Name of the database created in the cluster."
  type        = string
  default     = "app"
}

variable "db_master_username" {
  description = "Master username. The password is generated and stored in Secrets Manager by RDS."
  type        = string
  default     = "app_admin"
}

variable "db_min_capacity" {
  description = "Minimum Aurora Capacity Units. 0 lets the database pause when idle (compute charge drops to zero)."
  type        = number
  default     = 0
}

variable "db_max_capacity" {
  description = "Maximum Aurora Capacity Units (1 ACU is about 2 GiB of memory). Keep it small so a spike can't run up the bill."
  type        = number
  default     = 2
}

variable "db_seconds_until_auto_pause" {
  description = "Seconds without connections before the database pauses, 300 (5 minutes) to 86400 (1 day). Only used when db_min_capacity is 0."
  type        = number
  default     = 600

  validation {
    condition     = var.db_seconds_until_auto_pause >= 300 && var.db_seconds_until_auto_pause <= 86400
    error_message = "db_seconds_until_auto_pause must be between 300 and 86400."
  }
}

variable "db_backup_retention_days" {
  description = "Days of automated backups to keep (1-35)."
  type        = number
  default     = 1
}

variable "db_deletion_protection" {
  description = "Stop the cluster from being deleted (also blocks `terraform destroy`)."
  type        = bool
  default     = false
}

variable "db_skip_final_snapshot" {
  description = "Delete the cluster without a final snapshot. true suits demos; set false to keep your data."
  type        = bool
  default     = true
}

variable "db_connection_container" {
  description = "Container that receives the connection settings: DB_HOST, DB_PORT, DB_NAME, DB_ENGINE and DB_CONNECT_TIMEOUT_SECONDS as environment variables, and DB_USERNAME and DB_PASSWORD from Secrets Manager. Empty injects nothing; wire the outputs yourself."
  type        = string
  default     = ""
}

variable "db_connect_timeout_seconds" {
  description = "Value of DB_CONNECT_TIMEOUT_SECONDS. Keep it above the wake-up time after a pause (about 15 seconds, 30+ after a day)."
  type        = number
  default     = 30
}
