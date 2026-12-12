# ============================================================
# SECTION: ELASTICACHE & REDIS
# ============================================================

# Subnet Group
resource "aws_elasticache_subnet_group" "bedrock_cache_subnet" {
  name       = "bedrock-cache-subnets"
  subnet_ids = [aws_subnet.private[0].id, aws_subnet.private[1].id]

  tags = {
    Name = "${var.project_name}-cache-subnets"
  }
}

# Security Group
resource "aws_security_group" "bedrock_redis_cache_sg" {
  name        = "bedrock-cache-sg"
  description = "Allow TCP 6379 inbound traffic"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-cache-sg"
  }
}

resource "aws_vpc_security_group_ingress_rule" "allow_tcp_6379" {
  security_group_id = aws_security_group.bedrock_redis_cache_sg.id
  cidr_ipv4         = "10.0.0.0/16"
  from_port         = 6379
  ip_protocol       = "tcp"
  to_port           = 6379
}

# ElastiCache Cluster
resource "aws_elasticache_cluster" "bedrock_redis_cache" {
  cluster_id                 = "bedrock-cart-redis"
  engine                     = "redis"
  node_type                  = "cache.t4g.micro"
  num_cache_nodes            = 1
  transit_encryption_enabled = false
  security_group_ids         = [aws_security_group.bedrock_redis_cache_sg.id]
  subnet_group_name          = aws_elasticache_subnet_group.bedrock_cache_subnet.name

  tags = {
    Name = "${var.project_name}-redis-cache"
  }
}