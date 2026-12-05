locals {
  lab        = jsondecode(file(get_env("LAB_OUTPUTS_FILE")))
  state_path = get_env("LAB_STATE_DIR", "")
  bucket     = get_env("LAB_STATE_BUCKET", "")
  unit       = path_relative_to_include()
  state_base = "karpenter-lab/${local.lab.name}"
}

generate "backend" {
  path              = "lab_backend.tf.json"
  if_exists         = "overwrite"
  disable_signature = true
  contents = local.bucket == "" ? jsonencode({
    terraform = {
      backend = {
        local = { path = "${local.state_path}/${local.unit}.tfstate" }
      }
    }
    }) : jsonencode({
    terraform = {
      backend = {
        s3 = {
          bucket               = local.bucket
          key                  = "${local.state_base}/${local.unit}.tfstate"
          region               = local.lab.region
          encrypt              = true
          use_lockfile         = true
          workspace_key_prefix = "${local.state_base}/workspaces"
          allowed_account_ids  = [local.lab.account_id]
        }
      }
    }
  })
}

inputs = {
  lab = local.lab
}
