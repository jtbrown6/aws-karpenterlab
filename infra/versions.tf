terraform {
  required_version = "= 1.17.3"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.75.0"
    }
  }

  # By default, the scripts keep state under .lab/.
  # For an existing S3 bucket, scripts/init-infra.sh generates the backend
  # declaration before init. The lab never creates or owns that bucket.
}

provider "aws" {
  region              = var.region
  allowed_account_ids = [var.account_id]

  default_tags {
    tags = local.tags
  }
}
