terraform {
  source = "../modules//preview"
}

locals {
  karpenter = read_terragrunt_config("../live/karpenter/settings.hcl").locals
  iam       = read_terragrunt_config("../live/iam-example/settings.hcl").locals
}

# No remote backend or connection to AWS. Atlantis stores this plan in its
# checkout. It is disposable and may be reset when the checkout is cleaned.
inputs = {
  ami_alias               = local.karpenter.ami_alias
  enabled                 = local.iam.enabled
  include_instance_status = local.iam.include_instance_status
}
