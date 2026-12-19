# Basic application module

A Terraform module for a small web application on AWS that grows when real users arrive and shrinks to a small, predictable floor when they leave. Built for student projects, hackathons and demos with spiky traffic.

```
browser ──► CloudFront ──(default)──► private S3 bucket          static frontend
                  └─────(/api/*)────► Application Load Balancer
                                         └──► ECS Fargate tasks   auto scaling, min 1 / max 4
                                                └──► Aurora Serverless v2   pauses at 0 ACUs
```

| Layer | What the module creates | Why it fits spiky traffic |
|-------|------------------------|---------------------------|
| Frontend | Private S3 bucket, CloudFront with Origin Access Control, a CloudFront Function for SPA routes | No server to keep running. CloudFront's always-free monthly allowance (1 TB out, 10 million requests) covers almost any student project, HTTPS included |
| Backend | ECR repositories, ECS cluster, Fargate service, ALB, target-tracking auto scaling on CPU or requests per task | Fargate bills per second; tasks are added when load climbs and removed when it drops |
| Database | Aurora Serverless v2 (PostgreSQL 16 by default), minimum 0 ACUs, auto-pause, password in Secrets Manager | Compute drops to $0 while paused |
| Network | VPC with public and private subnets in 2 AZs, **no NAT gateway** by default | A NAT gateway is billed every hour and can cost more than the rest of the stack |
| Guard rails | AWS Budgets monthly alert, maximum task count, maximum ACUs | A bug or a spike can't scale the bill without limit |

Security groups are chained: only CloudFront can reach the ALB (CloudFront's managed prefix list plus a secret origin header), only the ALB can reach the tasks, and only the tasks can reach the database.

## What it costs

It does not scale to exactly $0. Left completely idle, it costs roughly **$35 a month** in US East (N. Virginia), almost all of it the load balancer and its public addresses:

| Component | Idle month (approx.) |
|-----------|----------------------|
| Application Load Balancer | $16.40 |
| Public IPv4 addresses (ALB in 2 zones) | $7.30 |
| Fargate, 1 task (0.25 vCPU, 0.5 GB, ARM) | $7.20 |
| Public IPv4 on that task | $3.65 |
| Aurora Serverless v2, paused (storage only) | $0.10 |
| S3 + CloudFront | ~$0 |
| **Total** | **~$35** |

Truly pay-per-use: extra Fargate tasks, Aurora compute ($0.12 per ACU-hour while awake), Aurora I/O, CloudFront and S3. A two-hour demo with Aurora at 2 ACUs adds about $0.48. Prices differ per region: check yours in the [AWS Pricing Calculator](https://calculator.aws/).

Set `create = false` and apply to delete everything when the project ends.

## Usage

The module has no provider or backend block, so you can call it from plain Terraform with a `.tfvars` file or from Terragrunt with `inputs`.

### Terraform + tfvars

```hcl
module "app" {
  source = "git::https://github.com/Dar-111001/basic-application-module.git?ref=v1.0.0"

  name                = "myapp-dev"
  budget_alert_emails = ["me@example.com"]
  ecr_repositories    = ["myapp-dev-api"]

  container_name = "api"
  container_port = 8080
  container_definitions = {
    api = {
      image        = "<account>.dkr.ecr.us-east-1.amazonaws.com/myapp-dev-api:latest"
      portMappings = [{ name = "http", containerPort = 8080, hostPort = 8080, protocol = "tcp" }]
    }
  }

  # DB_HOST, DB_PORT, DB_NAME, DB_USERNAME, DB_PASSWORD, DB_CONNECT_TIMEOUT_SECONDS
  db_connection_container = "api"
}
```

Full example: [`examples/tfvars`](examples/tfvars).

### Terragrunt

```hcl
terraform {
  source = "git::https://github.com/Dar-111001/basic-application-module.git?ref=v1.0.0"
}

inputs = {
  name           = "myapp-dev"
  container_name = "api"
  container_port = 8080
  container_definitions = { api = { image = "...", portMappings = [...] } }
}
```

Full example with remote state and a generated provider: [`examples/terragrunt`](examples/terragrunt).

## Deploying

1. **Create the image registry and push your image.** The service can't start before its image exists:
   ```bash
   terraform apply -target=module.app.module.ecr
   aws ecr get-login-password | docker login --username AWS --password-stdin <registry_url>
   docker build --platform linux/arm64 -t <repository_url>:latest . && docker push <repository_url>:latest
   ```
2. **Apply everything:** `terraform plan -out=tfplan`, read it, `terraform apply tfplan`.
3. **Publish the frontend:** run the command in `terraform output frontend_deploy_command` (it syncs your build folder to S3 and invalidates CloudFront).
4. **Open** `terraform output app_url`.

## Make your app pause-friendly

The database only pauses when nothing is connected. In your API:

- **Keep `/health` away from the database.** The ALB checks every task every 30 seconds; a health check that queries the database means it never pauses.
- **Let idle connections go.** Configure your pool to close idle connections after a few minutes.
- **Wait for the wake-up.** Use `DB_CONNECT_TIMEOUT_SECONDS` (30 by default) as the connection timeout and retry once. The first query after a pause takes about 15 seconds, 30+ after a day.
- **Skip RDS Proxy.** It keeps its own connections open, so the database never pauses.
- **Call your API under `/api/`** on the same origin. CloudFront sends those paths to the ALB, so there is no CORS.

## Inputs

The most used ones; every input is documented in [`variables.tf`](variables.tf).

| Name | Default | Description |
|------|---------|-------------|
| `create` | `true` | `false` deletes every resource on the next apply |
| `name` | (required) | Prefix for every resource name |
| `budget_limit_usd` / `budget_alert_emails` | `10` / `[]` | Monthly budget alert; skipped when no emails |
| `vpc_cidr` / `az_count` | `10.0.0.0/16` / `2` | Network |
| `enable_nat_gateway` | `false` | Move tasks to private subnets behind a NAT gateway |
| `create_frontend` | `true` | S3 + CloudFront; when `false` the ALB is the entry point |
| `api_path_patterns` | `["/api/*"]` | Paths CloudFront sends to the ALB |
| `frontend_aliases` / `frontend_certificate_arn` | `[]` / `""` | Custom domain (certificate in us-east-1) |
| `ecr_repositories` | `[]` | ECR repositories to create |
| `container_definitions` | (required) | Containers of the task, in the [ecs service module](https://registry.terraform.io/modules/terraform-aws-modules/ecs/aws/latest/submodules/service) format |
| `container_name` / `container_port` | (required) | Where the ALB sends traffic |
| `health_check_path` | `/health` | ALB health check |
| `task_cpu` / `task_memory` / `cpu_architecture` | `256` / `512` / `ARM64` | Task size |
| `min_tasks` / `max_tasks` | `1` / `4` | Auto scaling range; equal values turn it off |
| `autoscaling_cpu_target` / `autoscaling_requests_per_target` | `60` / `0` | Target-tracking policies (0 disables one) |
| `volumes` | `null` | Task volumes such as EFS |
| `task_exec_ssm_param_arns` / `task_exec_secret_arns` | `[]` | Secrets the containers may read |
| `alb_certificate_arn` / `alb_domain_name` | `""` | HTTPS on the ALB (and CloudFront to ALB over HTTPS) |
| `create_database` | `true` | Aurora Serverless v2 |
| `db_engine` / `db_engine_version` | `aurora-postgresql` / `16.6` | Pausing needs PostgreSQL 13.15, 14.12, 15.7, 16.3+ or MySQL 3.08.0+ |
| `db_min_capacity` / `db_max_capacity` | `0` / `2` | ACU range; 0 allows pausing |
| `db_seconds_until_auto_pause` | `600` | 300 (5 min) to 86400 (1 day) |
| `db_connection_container` | `""` | Container that gets the DB connection env vars and secrets |

## Outputs

`app_url`, `frontend_bucket_name`, `cloudfront_distribution_id`, `frontend_deploy_command`, `alb_dns_name`, `registry_url`, `ecr_repository_urls`, `ecs_cluster_name`, `ecs_service_name`, `task_security_group_id`, `vpc_id`, `public_subnet_ids`, `private_subnet_ids`, `db_endpoint`, `db_port`, `db_name`, `db_master_user_secret_arn` and more in [`outputs.tf`](outputs.tf).

## Testing

```bash
terraform init
terraform test   # plans against a mocked AWS provider: no credentials, nothing created
```

## Requirements

Terraform 1.10+, AWS provider 6.71+. Built on the official [terraform-aws-modules](https://github.com/terraform-aws-modules) (vpc, alb, ecs, rds-aurora, s3-bucket, cloudfront, ecr).
