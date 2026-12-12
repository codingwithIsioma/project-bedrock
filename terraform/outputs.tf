output "region" {
  value = var.aws_region
}

output "cluster_name" {
  value = aws_eks_cluster.control_plane.name
}

output "cluster_endpoint" {
  value = aws_eks_cluster.control_plane.endpoint
}

output "vpc_id" {
  value = aws_vpc.main.id
}

output "ecr_repository_prefix" {
  value = trimsuffix(aws_ecr_repository.ecr_service["adservice"].repository_url, "/adservice")
}

output "redis_endpoint" {
  value = aws_elasticache_cluster.bedrock_redis_cache.cache_nodes[0].address
}

output "redis_secret_name" {
  value = aws_secretsmanager_secret.bedrock_redis_secret.name
}

output "github_actions_role_arn" {
  value = aws_iam_role.gh_role.arn
}