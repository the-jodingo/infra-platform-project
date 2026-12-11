variable "name" {
  description = "Name prefix for every resource"
  type        = string
}

variable "cluster_name" {
  description = "EKS cluster name, used in the subnet discovery tags"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC (a /16 is expected)"
  type        = string
}

variable "az_count" {
  description = "Number of Availability Zones"
  type        = number
}
