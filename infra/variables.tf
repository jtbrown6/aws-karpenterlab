variable "account_id" {
  type        = string
  description = "The personal AWS account that may receive this lab."
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Provide a 12-digit AWS account ID."
  }
}

variable "region" {
  type        = string
  default     = "us-east-1"
  description = "Verify regional pricing, version support, and EC2 offerings before changing."
}

variable "name" {
  type        = string
  description = "Unique lab name, also used as a resource prefix."
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{3,25}$", var.name))
    error_message = "Use 4–26 lowercase letters, digits, or hyphens, starting with a letter."
  }
}

variable "admin_cidr" {
  type        = string
  description = "Your current public IPv4 address followed by /32."
  validation {
    condition     = endswith(var.admin_cidr, "/32") && can(cidrnetmask(var.admin_cidr))
    error_message = "Supply one IPv4 /32 for the public Kubernetes API."
  }
}

variable "admin_role_arn" {
  type        = string
  description = "IAM role ARN for your AWS CLI identity, including its path. An STS session ARN is invalid."
  validation {
    condition     = can(regex("^arn:aws:iam::[0-9]{12}:role/.+$", var.admin_role_arn))
    error_message = "Supply an IAM role ARN in the commercial AWS partition."
  }
}

variable "owner" {
  type        = string
  description = "Owner tag."
}

variable "expires_at" {
  type        = string
  description = "Expiry tag, e.g. 2026-12-06T22:00:00Z. It does not schedule deletion."
  validation {
    condition     = can(formatdate("YYYY", var.expires_at))
    error_message = "Use an RFC3339 timestamp."
  }
}

variable "addon_versions" {
  type = object({
    vpc-cni                = string
    coredns                = string
    kube-proxy             = string
    eks-pod-identity-agent = string
  })
  description = "Exact regional EKS add-on versions from scripts/preflight.sh."
}

variable "baseline_release_version" {
  type        = string
  description = "Exact EKS-managed AL2023 release from scripts/preflight.sh."
}

variable "enable_atlantis_iam" {
  type        = bool
  default     = false
  description = "Opt in to a narrow Atlantis Pod Identity role for a trusted private repository."
}

variable "atlantis_state_bucket" {
  type        = string
  default     = ""
  description = "Existing same-account, same-region S3 bucket for the live IAM unit."
}
