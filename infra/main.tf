data "aws_availability_zones" "available" {
  state = "available"
  filter {
    name   = "zone-type"
    values = ["availability-zone"]
  }
}

locals {
  kubernetes_version = "1.36"
  vpc_cidr           = "10.77.0.0/16"
  tags = {
    Lab       = var.name
    Owner     = var.owner
    Purpose   = "karpenter-weekend-lab"
    ExpiresAt = var.expires_at
  }
  eligible_zones = [
    for name, id in zipmap(data.aws_availability_zones.available.names, data.aws_availability_zones.available.zone_ids) :
    name if !contains(["use1-az3", "usw1-az2", "cac1-az3"], id)
  ]
  subnets = {
    for index, zone in slice(sort(local.eligible_zones), 0, 2) :
    zone => cidrsubnet(local.vpc_cidr, 8, index)
  }
  node_policies = toset([
    "AmazonEKSWorkerNodePolicy",
    "AmazonEC2ContainerRegistryPullOnly",
    "AmazonEKS_CNI_Policy",
  ])
}

resource "aws_vpc" "lab" {
  cidr_block           = local.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

resource "aws_internet_gateway" "lab" {
  vpc_id = aws_vpc.lab.id
  tags   = { Name = var.name }
}

resource "aws_subnet" "public" {
  for_each                = local.subnets
  vpc_id                  = aws_vpc.lab.id
  availability_zone       = each.key
  cidr_block              = each.value
  map_public_ip_on_launch = true
  tags = {
    Name                     = "${var.name}-${each.key}"
    "karpenter.sh/discovery" = var.name
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.lab.id
  tags   = { Name = "${var.name}-public" }
}

resource "aws_route" "internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.lab.id
}

resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

resource "aws_iam_role" "cluster" {
  name = "${var.name}-cluster"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "eks.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_eks_cluster" "lab" {
  name     = var.name
  role_arn = aws_iam_role.cluster.arn
  version  = local.kubernetes_version

  bootstrap_self_managed_addons = false
  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = false
  }
  upgrade_policy {
    support_type = "STANDARD"
  }
  vpc_config {
    subnet_ids              = [for subnet in aws_subnet.public : subnet.id]
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = [var.admin_cidr]
  }

  lifecycle {
    precondition {
      condition     = startswith(var.admin_role_arn, "arn:aws:iam::${var.account_id}:role/")
      error_message = "Use an administrative IAM role in the lab account."
    }
  }
  depends_on = [aws_iam_role_policy_attachment.cluster, aws_route_table_association.public]
}

resource "aws_eks_access_entry" "admin" {
  cluster_name  = aws_eks_cluster.lab.name
  principal_arn = var.admin_role_arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "admin" {
  cluster_name  = aws_eks_cluster.lab.name
  principal_arn = aws_eks_access_entry.admin.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope {
    type = "cluster"
  }
}

resource "aws_iam_role" "node" {
  for_each = toset(["baseline", "worker"])
  name     = "${var.name}-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "node" {
  for_each = {
    for pair in setproduct(toset(keys(aws_iam_role.node)), local.node_policies) :
    join("/", pair) => { role = pair[0], policy = pair[1] }
  }
  role       = aws_iam_role.node[each.value.role].name
  policy_arn = "arn:aws:iam::aws:policy/${each.value.policy}"
}

resource "aws_eks_access_entry" "worker" {
  cluster_name  = aws_eks_cluster.lab.name
  principal_arn = aws_iam_role.node["worker"].arn
  type          = "EC2_LINUX"
}

resource "aws_launch_template" "baseline" {
  name = "${var.name}-baseline"
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_type           = "gp3"
      volume_size           = 20
      encrypted             = true
      delete_on_termination = true
    }
  }
  credit_specification {
    cpu_credits = "standard"
  }
  dynamic "tag_specifications" {
    for_each = toset(["instance", "volume", "network-interface"])
    content {
      resource_type = tag_specifications.value
      tags          = merge(local.tags, { Name = "${var.name}-baseline" })
    }
  }
}

resource "aws_eks_addon" "vpc_cni" {
  cluster_name  = aws_eks_cluster.lab.name
  addon_name    = "vpc-cni"
  addon_version = var.addon_versions["vpc-cni"]
}

resource "aws_eks_node_group" "baseline" {
  cluster_name    = aws_eks_cluster.lab.name
  node_group_name = "${var.name}-baseline"
  node_role_arn   = aws_iam_role.node["baseline"].arn
  subnet_ids      = [for subnet in aws_subnet.public : subnet.id]
  instance_types  = ["t3.large"]
  capacity_type   = "ON_DEMAND"
  ami_type        = "AL2023_x86_64_STANDARD"
  release_version = var.baseline_release_version
  version         = local.kubernetes_version

  scaling_config {
    desired_size = 1
    min_size     = 1
    max_size     = 1
  }
  launch_template {
    id      = aws_launch_template.baseline.id
    version = tostring(aws_launch_template.baseline.latest_version)
  }
  labels = { "lab.aws-kubernetes/role" = "baseline" }
  depends_on = [
    aws_eks_addon.vpc_cni,
    aws_iam_role_policy_attachment.node,
  ]
}

resource "aws_eks_addon" "system" {
  for_each = {
    for name, version in var.addon_versions : name => version if name != "vpc-cni"
  }
  cluster_name  = aws_eks_cluster.lab.name
  addon_name    = each.key
  addon_version = each.value

  configuration_values = each.key == "coredns" ? jsonencode({ replicaCount = 1 }) : null
  depends_on           = [aws_eks_node_group.baseline]
}
