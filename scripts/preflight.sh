#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
need aws jq curl terraform terragrunt helm kubectl python3
load_config
check_account
check_bucket

[[ "$(aws --version)" == aws-cli/2.* ]] || die "Install AWS CLI v2."
[ "$(terraform version -json | jq -r .terraform_version)" = 1.17.3 ] || die "Install Terraform 1.17.3."
[[ "$(terragrunt --version)" == *"1.2.4" ]] || die "Install Terragrunt 1.2.4."
[[ "$(helm version --short)" == v3.19.2* ]] || die "Install Helm 3.19.2."
[ "$(kubectl version --client -o json | jq -r .clientVersion.minor)" = 36 ] || die "Install kubectl 1.36.x."

: "${LAB_ADMIN_ROLE_ARN:?Set the admin IAM role ARN}"
: "${LAB_OWNER:?Set an owner tag}"
: "${LAB_EXPIRES_AT:?Set the lab expiry timestamp}"
caller_arn="$(aws sts get-caller-identity --query Arn --output text)"
role_basename="${LAB_ADMIN_ROLE_ARN##*/}"
[[ "$LAB_ADMIN_ROLE_ARN" == "arn:aws:iam::$LAB_ACCOUNT_ID:role/"* ]] || die "Use an IAM role in your lab account."
[[ "$caller_arn" == "arn:aws:sts::$LAB_ACCOUNT_ID:assumed-role/$role_basename/"* ]] ||
  die "The AWS profile must assume LAB_ADMIN_ROLE_ARN."
public_ip="$(curl -4fsS --max-time 8 https://checkip.amazonaws.com | tr -d '\r\n')"
admin_cidr="${LAB_ADMIN_CIDR:-$public_ip/32}"
[ "$admin_cidr" = "$public_ip/32" ] || die "Configured CIDR differs from current egress $public_ip/32."
python3 - "$public_ip" "$LAB_EXPIRES_AT" <<'PY'
from datetime import datetime, timezone
from ipaddress import IPv4Address
import sys

if not IPv4Address(sys.argv[1]).is_global:
    sys.exit("Expected a publicly routed IPv4 address.")
expiry = datetime.fromisoformat(sys.argv[2].replace("Z", "+00:00"))
if expiry.tzinfo is None or expiry <= datetime.now(timezone.utc):
    sys.exit("Use a future lab expiry time with a timezone.")
PY

versions="$(aws eks describe-cluster-versions --cluster-versions "$K8S_VERSION")"
jq -e --arg version "$K8S_VERSION" '
  any(.clusterVersions[]; .clusterVersion == $version and (.versionStatus // .status) == "STANDARD_SUPPORT")
' <<<"$versions" >/dev/null || die "EKS $K8S_VERSION is outside standard support in $LAB_REGION."
clusters="$(aws eks list-clusters --output json)"
if jq -e --arg name "$LAB_NAME" '.clusters | index($name) != null' <<<"$clusters" >/dev/null; then
  die "Cluster already exists. For a resume, keep the original .lab inputs and inspect state."
fi
vpcs="$(aws ec2 describe-vpcs --filters "Name=tag:Lab,Values=$LAB_NAME")"
jq -e '.Vpcs | length == 0' <<<"$vpcs" >/dev/null || die "A VPC already uses this lab tag."

zones="$(aws ec2 describe-availability-zones --filters Name=state,Values=available Name=zone-type,Values=availability-zone |
  jq -cer '[.AvailabilityZones[] | select(.ZoneId != "use1-az3" and .ZoneId != "usw1-az2" and .ZoneId != "cac1-az3") | .ZoneName]
    | sort | .[:2] | select(length == 2)')"
offerings="$(aws ec2 describe-instance-type-offerings --location-type availability-zone \
  --filters Name=instance-type,Values=t3.large,m6i.large,m6a.large)"
jq -e --argjson zones "$zones" '
  [.InstanceTypeOfferings[] | select(.Location as $zone | $zones | index($zone))] as $offered |
  ([$offered[] | select(.InstanceType == "t3.large") | .Location] | unique | length == 2) and
  any($offered[]; .InstanceType == "m6i.large" or .InstanceType == "m6a.large")
' <<<"$offerings" >/dev/null || die "The first two AZs do not offer the required instance types."

quota="$(aws service-quotas get-service-quota --service-code ec2 --quota-code L-1216C47A --query Quota.Value --output text)"
awk -v quota="$quota" 'BEGIN {exit !(quota >= 8)}' ||
  die "On-Demand Standard vCPU quota is below 8. Check actual usage and available headroom."
eks_quota="$(aws service-quotas list-service-quotas --service-code eks |
  jq -er '[.Quotas[] | select(.QuotaName == "Clusters") | .Value] | first')"
awk -v used="$(jq '.clusters | length' <<<"$clusters")" -v quota="$eks_quota" 'BEGIN {exit !(used < quota)}' ||
  die "EKS cluster quota exhausted."

addon_versions='{}'
for addon in vpc-cni coredns kube-proxy eks-pod-identity-agent; do
  version="$(aws eks describe-addon-versions --addon-name "$addon" --kubernetes-version "$K8S_VERSION" |
    jq -er '[.addons[].addonVersions[] | select(.architecture | index("amd64")) |
      select(any(.compatibilities[]; .defaultVersion)) | .addonVersion] | first')"
  addon_versions="$(jq -c --arg addon "$addon" --arg version "$version" '. + {($addon): $version}' <<<"$addon_versions")"
done
release="$(aws ssm get-parameter --name "/aws/service/eks/optimized-ami/$K8S_VERSION/amazon-linux-2023/x86_64/standard/recommended/release_version" --query Parameter.Value --output text)"

live="${LAB_ENABLE_ATLANTIS_IAM:-false}"
[[ "$live" = true || "$live" = false ]] || die "LAB_ENABLE_ATLANTIS_IAM must be true or false."
if [ "$live" = true ] && [ -z "$LAB_STATE_BUCKET" ]; then
  die "Live IAM mode requires the existing remote state bucket."
fi

umask 077
mkdir -p "$LAB_STATE_DIR"
jq -n --arg account "$LAB_ACCOUNT_ID" --arg name "$LAB_NAME" --arg region "$LAB_REGION" \
  --arg cidr "$admin_cidr" --arg role "$LAB_ADMIN_ROLE_ARN" --arg owner "$LAB_OWNER" \
  --arg expiry "$LAB_EXPIRES_AT" --arg release "$release" --arg bucket "$LAB_STATE_BUCKET" \
  --argjson addons "$addon_versions" --argjson live "$live" \
  '{account_id:$account,name:$name,region:$region,admin_cidr:$cidr,admin_role_arn:$role,owner:$owner,
    expires_at:$expiry,baseline_release_version:$release,addon_versions:$addons,
    atlantis_state_bucket:$bucket,enable_atlantis_iam:$live}' > "$LAB_DIR/preflight.tfvars.json"
if [ -e "$LAB_DIR/infra.tfvars.json" ]; then
  cmp -s "$LAB_DIR/preflight.tfvars.json" "$LAB_DIR/infra.tfvars.json" ||
    die "Inputs changed. Review the old and new files before explicitly replacing the lab input file."
else
  cp "$LAB_DIR/preflight.tfvars.json" "$LAB_DIR/infra.tfvars.json"
fi
printf 'Checked account %s, region %s, EKS %s and admin CIDR %s.\n' "$LAB_ACCOUNT_ID" "$LAB_REGION" "$K8S_VERSION" "$admin_cidr"
printf 'Standard vCPU quota %s. Verify at least 8 vCPUs of unused quota before rolling.\n' "$quota"
printf 'Frozen Terraform inputs are in %s.\n' "$LAB_DIR/infra.tfvars.json"
"$ROOT/scripts/ami-releases.sh"
