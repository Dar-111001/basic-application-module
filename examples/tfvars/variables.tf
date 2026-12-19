variable "aws_region" {
  description = "Region to deploy into."
  type        = string
}

variable "name" {
  description = "Prefix for every resource name."
  type        = string
}

variable "tags" {
  description = "Tags for every resource."
  type        = map(string)
  default     = {}
}

variable "budget_limit_usd" {
  description = "Monthly budget in USD."
  type        = number
  default     = 10
}

variable "budget_alert_emails" {
  description = "Who gets the budget alerts."
  type        = list(string)
  default     = []
}

variable "api_image" {
  description = "Full image URI of the API, e.g. <account>.dkr.ecr.<region>.amazonaws.com/myapp-dev-api:latest."
  type        = string
}

variable "container_port" {
  description = "Port the API listens on."
  type        = number
  default     = 8080
}

variable "min_tasks" {
  description = "Tasks that always run."
  type        = number
  default     = 1
}

variable "max_tasks" {
  description = "Most tasks auto scaling may start."
  type        = number
  default     = 4
}

variable "db_min_capacity" {
  description = "Minimum ACUs. 0 lets Aurora pause."
  type        = number
  default     = 0
}

variable "db_max_capacity" {
  description = "Maximum ACUs."
  type        = number
  default     = 2
}

variable "db_seconds_until_auto_pause" {
  description = "Idle seconds before Aurora pauses."
  type        = number
  default     = 600
}
