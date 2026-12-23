output "ecr_registry" {
  description = "Registry hostname used by Jenkins image tags."
  value       = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com"
}

output "ecr_repositories" {
  value = { for name, repository in aws_ecr_repository.service : name => repository.repository_url }
}

output "eks_cluster_name" {
  value = module.eks.cluster_name
}

output "eks_cluster_endpoint" {
  value     = module.eks.cluster_endpoint
  sensitive = true
}

output "eks_cluster_iam_role_arn" {
  value = module.eks.cluster_iam_role_arn
}

output "eks_worker_iam_role_arn" {
  value = module.eks.eks_managed_node_groups["workers"].iam_role_arn
}

output "ebs_csi_iam_role_arn" {
  value = aws_iam_role.ebs_csi.arn
}

output "jenkins_iam_role_arn" {
  value = aws_iam_role.jenkins.arn
}

output "jenkins_instance_id" {
  value = aws_instance.jenkins.id
}

output "jenkins_public_ip" {
  value = aws_instance.jenkins.public_ip
}
