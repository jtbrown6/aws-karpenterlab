include "live" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "../../modules//iam-example"
}

locals {
  settings = read_terragrunt_config("settings.hcl").locals
}

inputs = {
  enabled                 = local.settings.enabled
  include_instance_status = local.settings.include_instance_status
}
