# One public and one private subnet per Availability Zone.
#
# Public subnets hold the load balancer and, by default, the Fargate tasks
# (with a public IP so they can pull images without a NAT gateway; their
# security group only accepts traffic from the load balancer). Private
# subnets have no route to the internet and hold the database.

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.9"

  create_vpc = var.create

  name = var.name
  cidr = var.vpc_cidr
  azs  = local.azs

  # 10.0.0.0/24, 10.0.1.0/24 ... public; 10.0.10.0/24, 10.0.11.0/24 ... private
  public_subnets  = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 8, i)]
  private_subnets = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 8, i + 10)]

  # A NAT gateway is billed every hour whether used or not. Off by default.
  enable_nat_gateway = var.enable_nat_gateway
  single_nat_gateway = true

  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = local.tags
}

locals {
  task_subnet_ids       = var.enable_nat_gateway ? module.vpc.private_subnets : module.vpc.public_subnets
  task_assign_public_ip = !var.enable_nat_gateway
}
