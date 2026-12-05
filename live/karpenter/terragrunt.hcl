include "live" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "../../modules//karpenter"
}

locals {
  settings = read_terragrunt_config("settings.hcl").locals
}

inputs = {
  ami_alias      = local.settings.ami_alias
  capacity_types = local.settings.capacity_types
}
