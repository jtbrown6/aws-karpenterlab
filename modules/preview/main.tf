terraform {
  required_version = "= 1.17.3"
}

variable "ami_alias" {
  type     = string
  nullable = true
}

variable "enabled" {
  type = bool
}

variable "include_instance_status" {
  type = bool
}

# This resource is built into Terraform. It only writes to its own local
# state. The preview intentionally has no AWS or Kubernetes provider.
resource "terraform_data" "requested_changes" {
  input = {
    ec2_node_class_ami_alias = var.ami_alias
    iam_example_enabled      = var.enabled
    iam_example_actions = concat(
      ["ec2:DescribeInstances"],
      var.include_instance_status ? ["ec2:DescribeInstanceStatus"] : [],
    )
  }
}
