# ============================================================
# SECTION: SECRETS MANAGER
# ============================================================
resource "aws_secretsmanager_secret" "bedrock_redis_secret" {
  name                    = "project-bedrock/cart-redis"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "bedrock_redis_value" {
  secret_id     = aws_secretsmanager_secret.bedrock_redis_secret.id
  secret_string = "${aws_elasticache_cluster.bedrock_redis_cache.cache_nodes[0].address}:6379"
}