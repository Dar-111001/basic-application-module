# Every value the example needs. Replace the <...> placeholders.

aws_region = "us-east-1"
name       = "myapp-dev"

tags = {
  Project     = "myapp"
  Environment = "dev"
}

# Step 1 of the build: a budget alert
budget_limit_usd    = 10
budget_alert_emails = ["<YOUR_EMAIL>"]

# Push your image to the ECR repository the module creates, then set this.
# First apply with: terraform apply -target=module.app.module.ecr
api_image      = "<ACCOUNT_ID>.dkr.ecr.us-east-1.amazonaws.com/myapp-dev-api:latest"
container_port = 8080

# 0.25 vCPU / 0.5 GB ARM tasks, between 1 and 4 of them
min_tasks = 1
max_tasks = 4

# Aurora PostgreSQL 16, pauses after 10 idle minutes, never above 2 ACUs
db_min_capacity             = 0
db_max_capacity             = 2
db_seconds_until_auto_pause = 600
