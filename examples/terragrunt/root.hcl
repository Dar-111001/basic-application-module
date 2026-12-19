# Shared Terragrunt settings: remote state and the AWS provider. Each
# environment folder (dev/, prod/ ...) includes this file.

locals {
  aws_region = "us-east-1"
}

remote_state {
  backend = "s3"
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite_terragrunt"
  }
  config = {
    bucket       = "<STATE_BUCKET_NAME>"
    key          = "${path_relative_to_include()}/terraform.tfstate"
    region       = local.aws_region
    encrypt      = true
    use_lockfile = true
  }
}

generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-HCL
    provider "aws" {
      region = "${local.aws_region}"
    }
  HCL
}
