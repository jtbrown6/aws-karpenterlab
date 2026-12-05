#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
need aws jq terraform
load_config
check_account
check_bucket
[ -s "$LAB_DIR/infra.tfvars.json" ] || die "Run scripts/preflight.sh first."
jq -e --arg name "$LAB_NAME" --arg acct "$LAB_ACCOUNT_ID" --arg region "$LAB_REGION" --arg bucket "$LAB_STATE_BUCKET" \
  '.name == $name and .account_id == $acct and .region == $region and .atlantis_state_bucket == $bucket' \
  "$LAB_DIR/infra.tfvars.json" >/dev/null || die "Generated inputs do not match this lab configuration."

key="karpenter-lab/$LAB_NAME/infra.tfstate"
if [ -n "$LAB_STATE_BUCKET" ]; then
  backend=s3
  settings="$(jq -n --arg bucket "$LAB_STATE_BUCKET" --arg key "$key" --arg region "$LAB_REGION" \
    --arg account "$LAB_ACCOUNT_ID" '{bucket:$bucket,key:$key,region:$region,encrypt:true,use_lockfile:true,allowed_account_ids:[$account]}')"
else
  backend=local
  settings="$(jq -n --arg path "$LAB_STATE_DIR/infra.tfstate" '{path:$path}')"
fi
# An intentional backend change needs explicit, reviewed state migration.
config="$ROOT/infra/backend.generated.tf.json"
new="$(jq -n --arg backend "$backend" --argjson settings "$settings" \
  '{terraform:{backend:{($backend):$settings}}}')"
if [ -f "$config" ] && [ "$(cat "$config")" != "$new" ]; then
  die "Infrastructure backend changed. Restore the original settings or explicitly migrate Terraform state."
fi
printf '%s\n' "$new" > "$config"
terraform -chdir="$ROOT/infra" init -input=false -lockfile=readonly
