terraform {
  required_version = "= 1.17.3"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.75.0"
    }
  }
}

variable "lab" {
  type = object({
    account_id = string
    region     = string
    name       = string
    tags       = map(string)
  })
}

variable "enabled" {
  type        = bool
  description = "Create the standalone exercise policy when true."
}

variable "include_instance_status" {
  type        = bool
  description = "Add ec2:DescribeInstanceStatus to the example policy."
}

provider "aws" {
  region              = var.lab.region
  allowed_account_ids = [var.lab.account_id]
}

locals {
  actions = concat(
    ["ec2:DescribeInstances"],
    var.include_instance_status ? ["ec2:DescribeInstanceStatus"] : [],
  )
}

resource "aws_iam_policy" "example" {
  count = var.enabled ? 1 : 0
  name  = "${var.lab.name}-iam-example"
  tags  = var.lab.tags
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = local.actions
      Resource = "*"
    }]
  })
}

output "policy_arn" {
  value = one(aws_iam_policy.example[*].arn)
}
