locals {
  pod_identity_trust = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Principal = { Service = "pods.eks.amazonaws.com" }
    }]
  })

  # Policy documents are derived from the official v1.14.3 template.
  karpenter_policy_names = toset([
    "node-lifecycle", "iam-integration", "eks-integration",
    "interruption", "zonal-shift", "resource-discovery",
  ])
  event_patterns = {
    health               = ["aws.health", "AWS Health Event"]
    spot                 = ["aws.ec2", "EC2 Spot Instance Interruption Warning"]
    rebalance            = ["aws.ec2", "EC2 Instance Rebalance Recommendation"]
    state-change         = ["aws.ec2", "EC2 Instance State-change Notification"]
    capacity-reservation = ["aws.ec2", "EC2 Capacity Reservation Instance Interruption Warning"]
  }
}

resource "aws_iam_role" "karpenter" {
  name               = "${var.name}-controller"
  assume_role_policy = local.pod_identity_trust
}

resource "aws_iam_policy" "karpenter" {
  for_each = local.karpenter_policy_names
  name     = "${var.name}-karpenter-${each.key}"
  policy = templatefile("${path.module}/policies/${each.key}.json.tftpl", {
    region        = var.region
    account_id    = var.account_id
    cluster_name  = aws_eks_cluster.lab.name
    node_role_arn = aws_iam_role.node["worker"].arn
    queue_arn     = aws_sqs_queue.interruptions.arn
  })
}

resource "aws_iam_role_policy_attachment" "karpenter" {
  for_each   = aws_iam_policy.karpenter
  role       = aws_iam_role.karpenter.name
  policy_arn = each.value.arn
}

resource "aws_eks_pod_identity_association" "karpenter" {
  cluster_name    = aws_eks_cluster.lab.name
  namespace       = "karpenter"
  service_account = "karpenter"
  role_arn        = aws_iam_role.karpenter.arn
  depends_on      = [aws_iam_role_policy_attachment.karpenter, aws_eks_addon.system]
}

resource "aws_sqs_queue" "interruptions" {
  name                      = "${var.name}-interruptions"
  message_retention_seconds = 300
  sqs_managed_sse_enabled   = true
}

resource "aws_cloudwatch_event_rule" "interruptions" {
  for_each = local.event_patterns
  name     = "${var.name}-${each.key}"
  event_pattern = jsonencode({
    source        = [each.value[0]]
    "detail-type" = [each.value[1]]
  })
}

resource "aws_sqs_queue_policy" "interruptions" {
  queue_url = aws_sqs_queue.interruptions.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowLabEventRules"
        Effect    = "Allow"
        Action    = "sqs:SendMessage"
        Principal = { Service = "events.amazonaws.com" }
        Resource  = aws_sqs_queue.interruptions.arn
        Condition = { ArnEquals = {
          "aws:SourceArn" = [for rule in aws_cloudwatch_event_rule.interruptions : rule.arn]
        } }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Action    = "sqs:*"
        Principal = "*"
        Resource  = aws_sqs_queue.interruptions.arn
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      }
    ]
  })
}

resource "aws_cloudwatch_event_target" "interruptions" {
  for_each   = aws_cloudwatch_event_rule.interruptions
  rule       = each.value.name
  arn        = aws_sqs_queue.interruptions.arn
  target_id  = "lab-interruptions"
  depends_on = [aws_sqs_queue_policy.interruptions]
}
