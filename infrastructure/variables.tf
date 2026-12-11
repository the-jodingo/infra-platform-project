variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Name used for the cluster, ECR repository, and tags"
  type        = string
  default     = "infra-platform"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "dev"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.30.0.0/16"
}

variable "az_count" {
  description = "Availability Zones to use (EKS needs at least 2)"
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "az_count must be 2 or 3."
  }
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version. Use a version in EKS standard support (1.35, 1.36, or 1.37 as of December 2026)."
  type        = string
  default     = "1.36"
}

variable "cluster_admin_cidrs" {
  description = "CIDR blocks allowed to reach the public EKS API endpoint, for example [\"203.0.113.10/32\"] for your own IP"
  type        = list(string)
}

variable "node_instance_types" {
  description = "Instance types for the managed node group"
  type        = list(string)
  default     = ["t3.medium"]
}

variable "node_min_size" {
  description = "Minimum number of worker nodes"
  type        = number
  default     = 1
}

variable "node_desired_size" {
  description = "Starting number of worker nodes"
  type        = number
  default     = 2
}

variable "node_max_size" {
  description = "Maximum number of worker nodes"
  type        = number
  default     = 3
}

variable "cluster_log_retention_days" {
  description = "Days to keep EKS control plane logs"
  type        = number
  default     = 30
}

variable "ecr_force_delete" {
  description = "Let terraform destroy delete the ECR repository even when it holds images (lab only)"
  type        = bool
  default     = true
}
