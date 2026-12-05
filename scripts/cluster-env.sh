#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
need aws jq kubectl terraform python3
load_config
check_account
umask 077
output="$(terraform -chdir="$ROOT/infra" output -json lab)"
jq -e --arg name "$LAB_NAME" --arg acct "$LAB_ACCOUNT_ID" --arg region "$LAB_REGION" \
  '.name == $name and .account_id == $acct and .region == $region' <<<"$output" >/dev/null ||
  die "Terraform outputs belong to a different lab."
printf '%s\n' "$output" > "$LAB_OUTPUTS_FILE"
aws eks update-kubeconfig --name "$LAB_NAME" --alias "$LAB_NAME" --kubeconfig "$KUBECONFIG"
python3 - "$LAB_DIR/cluster.env" <<'PY'
from pathlib import Path
from shlex import quote
import os
import sys

names = ("AWS_PROFILE", "AWS_DEFAULT_REGION", "AWS_REGION", "AWS_PAGER", "AWS_DEFAULT_OUTPUT", "AWS_EC2_METADATA_DISABLED",
         "KUBECONFIG", "KUBE_CONFIG_PATH", "LAB_OUTPUTS_FILE", "LAB_STATE_DIR", "LAB_STATE_BUCKET")
Path(sys.argv[1]).write_text("".join(f"export {key}={quote(os.environ[key])}\n" for key in names))
PY
kubectl --request-timeout=15s get nodes -o wide
printf 'Source %s before running the lab commands.\n' "$LAB_DIR/cluster.env"
