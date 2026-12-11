output "cluster_name" {
  description = "EKS cluster name"
  value       = aws_eks_cluster.this.name
}

output "cluster_endpoint" {
  description = "EKS API endpoint"
  value       = aws_eks_cluster.this.endpoint
}

output "kubeconfig_command" {
  description = "Run this to point kubectl at the cluster"
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${aws_eks_cluster.this.name}"
}

output "ecr_repository_url" {
  description = "Push images here; put this value in deploy/helm/infra-platform/values-eks.yaml"
  value       = aws_ecr_repository.app.repository_url
}

output "ci_push_policy_arn" {
  description = "Attach this IAM policy to the identity Jenkins uses"
  value       = aws_iam_policy.ci_push.arn
}

output "vpc_id" {
  description = "VPC ID"
  value       = module.networking.vpc_id
}
