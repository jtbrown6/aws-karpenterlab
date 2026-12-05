#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
need aws jq
load_config
check_account

ssm_path="/aws/service/eks/optimized-ami/$K8S_VERSION/amazon-linux-2023/x86_64/standard"
recommended="$(aws ssm get-parameter --name "$ssm_path/recommended/image_id" --query Parameter.Value --output text)"
images="$(aws ec2 describe-images --owners amazon --filters \
  "Name=name,Values=amazon-eks-node-al2023-x86_64-standard-$K8S_VERSION-v*" \
  Name=architecture,Values=x86_64 Name=state,Values=available)"
candidates="$(jq -ce --arg recommended "$recommended" '
  [.Images[] | select(.Name | test("-v[0-9]{8}$")) |
    {alias: ("al2023@" + (.Name | split("-") | last)), id:.ImageId, name:.Name}] |
  sort_by(.alias) | group_by(.alias) | map(select(length == 1) | first) |
  sort_by(.alias) as $images |
  ($images[] | select(.id == $recommended)) as $new |
  $images | map(select(.alias <= $new.alias)) | .[-10:]
' <<<"$images")" || die "The recommended AMI does not resolve to an available, unambiguous AL2023 image."

# Karpenter v1.14 resolves version aliases through these exact versioned SSM
# paths. EC2 still advertising an image does not prove that the alias works.
names=()
while IFS= read -r image_name; do
  names+=("$ssm_path/$image_name/image_id")
done < <(jq -r '.[].name' <<<"$candidates")

parameters="$(aws ssm get-parameters --names "${names[@]}")"
pair="$(jq -ce --arg recommended "$recommended" --arg path "$ssm_path" --argjson candidates "$candidates" '
  (.Parameters | map({key:.Name,value:.Value}) | from_entries) as $pins |
  [$candidates[] | select($pins[$path + "/" + .name + "/image_id"] == .id)] as $verified |
  ($verified[] | select(.id == $recommended)) as $new |
  {old: ($verified | map(select(.alias < $new.alias)) | last), new: $new}
' <<<"$parameters")" || die "The recommended AMI is visible in EC2 but its pinned SSM alias cannot be verified."

umask 077
jq . <<<"$pair" > "$LAB_DIR/ami-pair.json"
if jq -e '.old == null' <<<"$pair" >/dev/null; then
  jq -r '"Start:   \(.new.alias)  \(.new.id)"' <<<"$pair"
  printf '%s\n' 'No preceding compatible alias was found. Use the configuration-only drift exercise.'
else
  jq -r '"Start:   \(.old.alias)  \(.old.id)\nPromote: \(.new.alias)  \(.new.id)"' <<<"$pair"
fi
