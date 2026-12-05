#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
need aws jq kubectl helm
load_config
check_cluster

mode="${1:-preview}"
repo="${ATLANTIS_GITHUB_REPO:?Set ATLANTIS_GITHUB_REPO to owner/repo}"
user="${ATLANTIS_GITHUB_USER:?Set ATLANTIS_GITHUB_USER to the GitHub login for the token}"
url="${ATLANTIS_URL:?Set ATLANTIS_URL to the HTTPS tunnel origin, without /events}"
[[ "$repo" =~ ^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$ ]] || die "Use owner/repo."
[[ "$user" =~ ^[a-zA-Z0-9-]+$ ]] || die "Use a GitHub login."
[[ "$url" =~ ^https://[a-zA-Z0-9.-]+$ ]] || die "Use an HTTPS hostname without a path."
[[ "$mode" = preview || "$mode" = live-iam ]] || die "Use preview or live-iam."

if [ "$mode" = live-iam ]; then
  need gh
  jq -e --arg bucket "$LAB_STATE_BUCKET" '.atlantis_iam and .atlantis_bucket == $bucket' \
    "$LAB_OUTPUTS_FILE" >/dev/null || die "The live IAM Pod Identity association is missing."
  [ -n "$LAB_STATE_BUCKET" ] || die "Live IAM requires remote state."
  [ "$(gh api "repos/$repo" --jq .private)" = true ] || die "Live IAM mode requires a trusted private repository."
  check_bucket
fi

umask 077
config="$LAB_DIR/atlantis-repos.yaml"
cat > "$config" <<CONFIG
repos:
  - id: github.com/$repo
    workflow: terragrunt
    allowed_overrides: []
    allow_custom_workflows: false
    apply_requirements: [mergeable, undiverged]
workflows:
  terragrunt:
    plan:
      steps:
        - run: /plugins/terragrunt run -- plan -input=false -no-color -lock-timeout=30s -out="\$PLANFILE"
    apply:
      steps:
        - run: /plugins/terragrunt run -- apply -input=false -no-color -lock-timeout=30s "\$PLANFILE"
CONFIG

for secret in github-token webhook-secret; do
  [ -s "$LAB_DIR/$secret" ] || die "Create .lab/$secret with no trailing newline."
  LC_ALL=C grep -Eq '^[!-~]+$' "$LAB_DIR/$secret" || die "Check .lab/$secret for whitespace."
  [ "$(wc -l < "$LAB_DIR/$secret" | tr -d ' ')" = 0 ] || die "Do not add a newline to .lab/$secret."
done

kubectl create namespace atlantis --dry-run=client -o yaml | kubectl apply -f -
kubectl -n atlantis create secret generic atlantis-github \
  --from-file="github_token=$LAB_DIR/github-token" \
  --from-file="github_secret=$LAB_DIR/webhook-secret" \
  --dry-run=client -o yaml | kubectl apply -f -

args=(-f "$ROOT/helm/atlantis.yaml")
if [ "$mode" = live-iam ]; then
  kubectl -n atlantis create configmap atlantis-lab-inputs \
    --from-file="outputs.json=$LAB_OUTPUTS_FILE" --dry-run=client -o yaml | kubectl apply -f -
  overlay="$LAB_DIR/atlantis-live.json"
  jq -n --arg bucket "$LAB_STATE_BUCKET" --arg region "$LAB_REGION" '
    {disableApply:false,disableApplyAll:true,serviceAccount:{name:"atlantis-live-iam"},
     environment:{LAB_STATE_BUCKET:$bucket,LAB_OUTPUTS_FILE:"/lab-inputs/outputs.json",AWS_REGION:$region},
     extraVolumes:[{name:"ephemeral-data",emptyDir:{sizeLimit:"3Gi"}},
                   {name:"lab-inputs",configMap:{name:"atlantis-lab-inputs"}}],
     extraVolumeMounts:[{name:"ephemeral-data",mountPath:"/atlantis-data"},
                        {name:"lab-inputs",mountPath:"/lab-inputs",readOnly:true}]}
  ' > "$overlay"
  args+=(-f "$overlay")
fi

helm upgrade --install atlantis atlantis --repo https://runatlantis.github.io/helm-charts \
  --version "$ATLANTIS_CHART_VERSION" --namespace atlantis --reset-values --wait --timeout 8m \
  "${args[@]}" --set-file "repoConfig=$config" \
  --set-string "github.user=$user,orgAllowlist=github.com/$repo,atlantisUrl=$url"
kubectl -n atlantis get pods,svc
printf 'Atlantis mode: %s. Forward svc/atlantis to localhost before enabling the webhook.\n' "$mode"
