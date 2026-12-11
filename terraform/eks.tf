# ============================================================
# SECTION: ELASTIC KUBERNETES SERVICE
# ============================================================
# =============================
# Control Plane
# =============================
resource "aws_eks_cluster" "control_plane" {
  name                      = "project-bedrock-cluster"
  version                   = "1.37"
  role_arn                  = aws_iam_role.control_plane_role.arn
  enabled_cluster_log_types = ["api", "audit", "authenticator"]
  vpc_config {
    endpoint_public_access = true
    subnet_ids             = [aws_subnet.private[0].id, aws_subnet.private[1].id]
  }
  upgrade_policy {
    support_type = "STANDARD"
  }
  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  depends_on = [aws_iam_role_policy_attachment.control-plane-AmazonEKSClusterPolicy]

  tags = {
    Name = "${var.project_name}-eks-cluster"
  }
}

# =============================
# Worker Nodes
# =============================
resource "aws_eks_node_group" "worker_nodes" {
  cluster_name    = aws_eks_cluster.control_plane.name
  node_group_name = "bedrock-nodes"
  node_role_arn   = aws_iam_role.worker_nodes_role.arn
  subnet_ids      = [aws_subnet.private[0].id, aws_subnet.private[1].id]
  scaling_config {
    desired_size = 3
    max_size     = 3
    min_size     = 2
  }
  ami_type       = "AL2023_x86_64_STANDARD"
  instance_types = ["t3.medium"]

  depends_on = [aws_iam_role_policy_attachment.worker-node-AmazonEC2ContainerRegistryReadOnly, aws_iam_role_policy_attachment.worker-node-AmazonEKS_CNI_Policy, aws_iam_role_policy_attachment.worker-node-AmazonEKSWorkerNodePolicy]

  tags = {
    Name = "${var.project_name}-node-group"
  }
}

# =============================
# Cluster Add-ons
# =============================
resource "aws_eks_addon" "vpc_cni" {
  addon_name   = "vpc-cni"
  cluster_name = aws_eks_cluster.control_plane.name
}
resource "aws_eks_addon" "coredns" {
  addon_name   = "coredns"
  cluster_name = aws_eks_cluster.control_plane.name
  depends_on   = [aws_eks_node_group.worker_nodes]
}
resource "aws_eks_addon" "kube_proxy" {
  addon_name   = "kube-proxy"
  cluster_name = aws_eks_cluster.control_plane.name
}
resource "aws_eks_addon" "eks_pod_identity_agent" {
  addon_name   = "eks-pod-identity-agent"
  cluster_name = aws_eks_cluster.control_plane.name
}

# =============================
# Pod Identity Association
# =============================
resource "aws_eks_pod_identity_association" "pod_identity" {
  cluster_name    = aws_eks_cluster.control_plane.name
  namespace       = "kube-system"
  role_arn        = aws_iam_role.bedrock_lbc.arn
  service_account = "aws-load-balancer-controller"
  depends_on      = [aws_eks_addon.eks_pod_identity_agent]
}

# ============================
# Access Entries for IAM Users
# ============================
# Dev/Grader Access
resource "aws_eks_access_entry" "bedrock_dev" {
  cluster_name  = aws_eks_cluster.control_plane.name
  principal_arn = aws_iam_user.bedrock_dev.arn
}

resource "aws_eks_access_policy_association" "bedrock_dev" {
  cluster_name  = aws_eks_cluster.control_plane.name
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"
  principal_arn = aws_iam_user.bedrock_dev.arn

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.bedrock_dev]
}
# Github Action Access
resource "aws_eks_access_entry" "bedrock_github_action" {
  cluster_name  = aws_eks_cluster.control_plane.name
  principal_arn = aws_iam_role.gh_role.arn
}

resource "aws_eks_access_policy_association" "bedrock_github_action" {
  cluster_name  = aws_eks_cluster.control_plane.name
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  principal_arn = aws_iam_role.gh_role.arn

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.bedrock_github_action]
}
