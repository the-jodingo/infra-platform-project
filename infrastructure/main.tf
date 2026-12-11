locals {
  name         = "${var.project_name}-${var.environment}"
  cluster_name = "${var.project_name}-${var.environment}"
}

module "networking" {
  source = "./modules/networking"

  name         = local.name
  cluster_name = local.cluster_name
  vpc_cidr     = var.vpc_cidr
  az_count     = var.az_count
}
