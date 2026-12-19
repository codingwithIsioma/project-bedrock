# ============================================================
# SECTION: ECR REPOSITORIES
# ============================================================
# Creates a repository for all 11 services
resource "aws_ecr_repository" "ecr_service" {
  for_each             = var.ecr_services
  name                 = "project-bedrock/${each.value}"
  image_tag_mutability = "MUTABLE"
  image_scanning_configuration {
    scan_on_push = true
  }
  force_delete = true

  tags = {
    Name = "${var.project_name}-${each.value}"
  }
}

# Attaches the lifecycle policy to each service's repository
resource "aws_ecr_lifecycle_policy" "ecr_service_policy" {
  for_each   = var.ecr_services
  repository = aws_ecr_repository.ecr_service[each.key].name
  policy = jsonencode({
    "rules" : [{
      "rulePriority" : 1,
      "description" : "Keep last 10 images",
      "selection" : {
        "tagStatus" : "any",
        "countType" : "imageCountMoreThan",
        "countNumber" : 10
      },
      "action" : {
        "type" : "expire"
      }
    }]
  })
}
