output "lab" {
  value = {
    name                 = aws_eks_cluster.lab.name
    region               = var.region
    account_id           = var.account_id
    kubernetes_version   = aws_eks_cluster.lab.version
    vpc_id               = aws_vpc.lab.id
    worker_role          = aws_iam_role.node["worker"].name
    security_group_id    = aws_eks_cluster.lab.vpc_config[0].cluster_security_group_id
    baseline_group       = aws_eks_node_group.baseline.node_group_name
    baseline_ami_release = aws_eks_node_group.baseline.release_version
    interruption_queue   = aws_sqs_queue.interruptions.name
    addon_versions       = var.addon_versions
    tags                 = local.tags
    atlantis_iam         = var.enable_atlantis_iam
    atlantis_bucket      = var.atlantis_state_bucket
  }
}
