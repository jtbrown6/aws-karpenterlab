locals {
  atlantis_state_prefix = "karpenter-lab/${var.name}"
  atlantis_state_key    = "${local.atlantis_state_prefix}/iam-example.tfstate"
  fixture_arn           = "arn:aws:iam::${var.account_id}:policy/${var.name}-iam-example"
}

resource "aws_iam_role" "atlantis" {
  count              = var.enable_atlantis_iam ? 1 : 0
  name               = "${var.name}-atlantis-iam"
  assume_role_policy = local.pod_identity_trust

  lifecycle {
    precondition {
      condition     = length(var.atlantis_state_bucket) > 2
      error_message = "Set atlantis_state_bucket to the existing versioned state bucket for live IAM mode."
    }
  }
}

resource "aws_iam_role_policy" "atlantis" {
  count = var.enable_atlantis_iam ? 1 : 0
  name  = "iam-fixture-only"
  role  = aws_iam_role.atlantis[0].id

  # No permission to attach policies, create roles, administer the cluster,
  # or access the infrastructure and Karpenter state files.
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "iam:CreatePolicy", "iam:DeletePolicy", "iam:GetPolicy",
          "iam:TagPolicy", "iam:UntagPolicy", "iam:ListPolicyTags",
          "iam:CreatePolicyVersion", "iam:DeletePolicyVersion",
          "iam:GetPolicyVersion", "iam:ListPolicyVersions", "iam:SetDefaultPolicyVersion",
        ]
        Resource = local.fixture_arn
      },
      {
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = "arn:aws:s3:::${var.atlantis_state_bucket}"
        Condition = { StringLike = {
          "s3:prefix" = [local.atlantis_state_key, "${local.atlantis_state_prefix}/workspaces/*"]
        } }
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "arn:aws:s3:::${var.atlantis_state_bucket}/${local.atlantis_state_key}"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "arn:aws:s3:::${var.atlantis_state_bucket}/${local.atlantis_state_key}.tflock"
      },
    ]
  })
}

resource "aws_eks_pod_identity_association" "atlantis" {
  count           = var.enable_atlantis_iam ? 1 : 0
  cluster_name    = aws_eks_cluster.lab.name
  namespace       = "atlantis"
  service_account = "atlantis-live-iam"
  role_arn        = aws_iam_role.atlantis[0].arn
  depends_on      = [aws_iam_role_policy.atlantis, aws_eks_addon.system]
}
