# -----------------------------------------------------------------------------
# Entry points
# -----------------------------------------------------------------------------

output "app_url" {
  description = "Open this in a browser: CloudFront when there is a frontend, otherwise the load balancer."
  value = (
    local.create_frontend ? "https://${length(var.frontend_aliases) > 0 ? var.frontend_aliases[0] : module.cdn.cloudfront_distribution_domain_name}" :
    var.create ? "${local.alb_https_enabled ? "https" : "http"}://${var.alb_domain_name != "" ? var.alb_domain_name : module.alb.dns_name}" : null
  )
}

# -----------------------------------------------------------------------------
# Frontend
# -----------------------------------------------------------------------------

output "frontend_bucket_name" {
  description = "Upload the frontend build here: aws s3 sync <build dir> s3://<this> --delete"
  value       = local.create_frontend ? module.frontend_bucket.s3_bucket_id : null
}

output "cloudfront_distribution_id" {
  description = "Invalidate the cache after an upload: aws cloudfront create-invalidation --distribution-id <this> --paths '/*'"
  value       = local.create_frontend ? module.cdn.cloudfront_distribution_id : null
}

output "cloudfront_domain_name" {
  description = "The *.cloudfront.net name, for a CNAME or Route 53 alias record."
  value       = local.create_frontend ? module.cdn.cloudfront_distribution_domain_name : null
}

output "cloudfront_hosted_zone_id" {
  description = "Hosted zone ID of the distribution, for a Route 53 alias record."
  value       = local.create_frontend ? module.cdn.cloudfront_distribution_hosted_zone_id : null
}

output "frontend_deploy_command" {
  description = "Upload a frontend build and refresh CloudFront. Replace ./dist with your build folder."
  value       = local.create_frontend ? "aws s3 sync ./dist s3://${module.frontend_bucket.s3_bucket_id} --delete && aws cloudfront create-invalidation --distribution-id ${module.cdn.cloudfront_distribution_id} --paths '/*'" : null
}

# -----------------------------------------------------------------------------
# Backend
# -----------------------------------------------------------------------------

output "alb_dns_name" {
  description = "DNS name of the load balancer."
  value       = var.create ? module.alb.dns_name : null
}

output "alb_zone_id" {
  description = "Hosted zone ID of the load balancer, for a Route 53 alias record."
  value       = var.create ? module.alb.zone_id : null
}

output "alb_security_group_id" {
  description = "Security group of the load balancer."
  value       = var.create ? module.alb.security_group_id : null
}

output "registry_url" {
  description = "ECR registry host, for docker login and image names."
  value       = length(module.ecr) > 0 ? split("/", values(module.ecr)[0].repository_url)[0] : null
}

output "ecr_repository_urls" {
  description = "ECR repository URL per repository name."
  value       = { for k, m in module.ecr : k => m.repository_url }
}

output "ecs_cluster_name" {
  description = "ECS cluster name."
  value       = var.create ? module.ecs_cluster.name : null
}

output "ecs_service_name" {
  description = "ECS service name. Roll out new images with: aws ecs update-service --cluster <cluster> --service <this> --force-new-deployment"
  value       = var.create ? module.ecs_service.name : null
}

output "task_security_group_id" {
  description = "Security group of the tasks. Allow it on anything else the tasks must reach (e.g. an EFS file system)."
  value       = var.create ? module.ecs_service.security_group_id : null
}

output "task_exec_role_arn" {
  description = "IAM role ECS uses to pull images, write logs and read secrets."
  value       = var.create ? module.ecs_service.task_exec_iam_role_arn : null
}

output "task_role_arn" {
  description = "IAM role your code runs as."
  value       = var.create ? module.ecs_service.tasks_iam_role_arn : null
}

# -----------------------------------------------------------------------------
# Network
# -----------------------------------------------------------------------------

output "vpc_id" {
  description = "ID of the VPC."
  value       = module.vpc.vpc_id
}

output "vpc_cidr_block" {
  description = "IP range of the VPC."
  value       = module.vpc.vpc_cidr_block
}

output "public_subnet_ids" {
  description = "Public subnets (load balancer, and tasks when there is no NAT gateway)."
  value       = module.vpc.public_subnets
}

output "private_subnet_ids" {
  description = "Private subnets (database, and tasks when there is a NAT gateway)."
  value       = module.vpc.private_subnets
}

output "availability_zones" {
  description = "Availability Zones in use, in subnet order."
  value       = local.azs
}

# -----------------------------------------------------------------------------
# Database
# -----------------------------------------------------------------------------

output "db_endpoint" {
  description = "Writer endpoint of the Aurora cluster."
  value       = local.create_database ? module.database.cluster_endpoint : null
}

output "db_reader_endpoint" {
  description = "Reader endpoint of the Aurora cluster."
  value       = local.create_database ? module.database.cluster_reader_endpoint : null
}

output "db_port" {
  description = "Database port."
  value       = local.create_database ? local.db_port : null
}

output "db_name" {
  description = "Name of the database."
  value       = local.create_database ? var.db_name : null
}

output "db_master_user_secret_arn" {
  description = "Secrets Manager secret with the master username and password (JSON keys username and password)."
  value       = local.create_database ? local.db_secret_arn : null
}

output "db_security_group_id" {
  description = "Security group of the database."
  value       = local.create_database ? module.database.security_group_id : null
}
