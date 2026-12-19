# ============================================================
# SECTION: IAM ROLES & POLICIES
# ============================================================
# =============================
# Control Plane IAM Policy
# =============================
resource "aws_iam_role" "control_plane_role" {
  name = "${var.project_name}-control-plane-iam-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "sts:AssumeRole",
          "sts:TagSession"
        ]
        Effect = "Allow"
        Principal = {
          Service = "eks.amazonaws.com"
        }
      },
    ]
  })

  tags = {
    Name = "${var.project_name}-control-plane-role"
  }
}

# Attach AWS-managed policies the control plane needs
resource "aws_iam_role_policy_attachment" "control-plane-AmazonEKSClusterPolicy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
  role       = aws_iam_role.control_plane_role.name
}

# =============================
# Worker Nodes IAM Policies
# =============================
resource "aws_iam_role" "worker_nodes_role" {
  name = "${var.project_name}-worker-nodes-iam-role"
  assume_role_policy = jsonencode({
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
    }]
    Version = "2012-10-17"
  })

  tags = {
    Name = "${var.project_name}-worker-nodes-role"
  }
}

# Attach AWS-managed policies the worker nodes need
resource "aws_iam_role_policy_attachment" "worker-node-AmazonEKSWorkerNodePolicy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
  role       = aws_iam_role.worker_nodes_role.name
}
resource "aws_iam_role_policy_attachment" "worker-node-AmazonEKS_CNI_Policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
  role       = aws_iam_role.worker_nodes_role.name
}
resource "aws_iam_role_policy_attachment" "worker-node-AmazonEC2ContainerRegistryReadOnly" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
  role       = aws_iam_role.worker_nodes_role.name
}

# =======================================
# AWS Load Balancer Controller IAM Policy
# =======================================
data "aws_iam_policy_document" "assume_role" {
  statement {
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }

    actions = [
      "sts:AssumeRole",
      "sts:TagSession"
    ]
  }
}

resource "aws_iam_role" "bedrock_lbc" {
  name               = "bedrock-lbc"
  assume_role_policy = data.aws_iam_policy_document.assume_role.json

  tags = {
    Name = "${var.project_name}-bedrock-lb-controller-role"
  }
}

resource "aws_iam_policy" "lb_controller" {
  name   = "${var.project_name}-bedrock-lb-controller-policy"
  policy = file("${path.module}/iam_policy.json")

  tags = {
    Name = "${var.project_name}-bedrock-lb-controller-policy"
  }
}

resource "aws_iam_role_policy_attachment" "lb_controller" {
  policy_arn = aws_iam_policy.lb_controller.arn
  role       = aws_iam_role.bedrock_lbc.name
}

# =======================
# IAM Users & Roles
# =======================
# Dev/Grader User
# import user and user policy if you are doing a brief teardown
resource "aws_iam_user" "bedrock_dev" {
  name = "bedrock-dev-view"

  tags = {
    Name = "${var.project_name}-bedrock-dev-user"
  }
}

resource "aws_iam_user_policy_attachment" "bedrock_dev_ro" {
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
  user       = aws_iam_user.bedrock_dev.name
}

# Github Actions
data "tls_certificate" "gh" {
  url = "https://token.actions.githubusercontent.com"
}

locals {
  oidc_host = replace("https://token.actions.githubusercontent.com", "https://", "")
}

resource "aws_iam_openid_connect_provider" "gh" {
  client_id_list  = ["sts.amazonaws.com"]
  url             = "https://token.actions.githubusercontent.com"
  thumbprint_list = [data.tls_certificate.gh.certificates[0].sha1_fingerprint]
}

resource "aws_iam_role" "gh_role" {
  name = "bedrock-github-actions"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = aws_iam_openid_connect_provider.gh.arn }
      Condition = {
        StringEquals = {
          "${local.oidc_host}:aud" = "sts.amazonaws.com"
        }
        StringLike = {
          "${local.oidc_host}:sub" = "repo:codingwithIsioma/project-bedrock:*"
          "${local.oidc_host}:sub" = "repo:codingwithIsioma@111141113/project-bedrock@1489044176:*"
        }
      }
    }]
  })

  tags = {
    Name = "${var.project_name}-gh-role"
  }
}

resource "aws_iam_role_policy_attachment" "gh_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
  role       = aws_iam_role.gh_role.name
}
