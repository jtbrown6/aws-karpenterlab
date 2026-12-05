#!/usr/bin/env bash

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAB_DIR="$ROOT/.lab"
K8S_VERSION=1.36
KARPENTER_VERSION=1.14.3
ATLANTIS_CHART_VERSION=7.9.0

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

need() {
  for tool in "$@"; do
    command -v "$tool" >/dev/null || die "Required tool missing: $tool"
  done
}

load_config() {
  [ -r "$LAB_DIR/config.env" ] || die "Copy scripts/lab.env.example to .lab/config.env and edit it."
  # shellcheck disable=SC1091
  source "$LAB_DIR/config.env"
  : "${AWS_PROFILE:?Set the AWS profile}"
  : "${LAB_ACCOUNT_ID:?Set the AWS account ID}"
  : "${LAB_NAME:?Set the cluster name}"
  : "${LAB_REGION:?Set the AWS region}"
  [[ "$LAB_NAME" =~ ^[a-z][a-z0-9-]{3,25}$ ]] || die "Invalid LAB_NAME."
  [[ "$LAB_ACCOUNT_ID" =~ ^[0-9]{12}$ ]] || die "Invalid LAB_ACCOUNT_ID."
  export AWS_PAGER="" AWS_DEFAULT_OUTPUT=json AWS_DEFAULT_REGION="$LAB_REGION" AWS_REGION="$LAB_REGION"
  export KUBECONFIG="$LAB_DIR/kubeconfig" KUBE_CONFIG_PATH="$LAB_DIR/kubeconfig"
  export LAB_OUTPUTS_FILE="$LAB_DIR/outputs.json" LAB_STATE_DIR="$LAB_DIR/state"
  export LAB_STATE_BUCKET="${LAB_STATE_BUCKET:-}"
  export AWS_EC2_METADATA_DISABLED=true
}

check_account() {
  local actual
  actual="$(aws sts get-caller-identity --query Account --output text)"
  [ "$actual" = "$LAB_ACCOUNT_ID" ] || die "AWS credentials resolve to $actual, expected $LAB_ACCOUNT_ID."
}

check_cluster() {
  check_account
  [ -s "$KUBECONFIG" ] || die "Run scripts/cluster-env.sh first."
  [ "$(kubectl config current-context)" = "$LAB_NAME" ] || die "Unexpected Kubernetes context."
  local kube_server aws_server
  kube_server="$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')"
  aws_server="$(aws eks describe-cluster --name "$LAB_NAME" --query cluster.endpoint --output text)"
  [ -n "$kube_server" ] && [ "$kube_server" = "$aws_server" ] || die "Kubeconfig and AWS EKS endpoint differ."
}

check_bucket() {
  [ -z "$LAB_STATE_BUCKET" ] && return 0
  local versioning location
  versioning="$(aws s3api get-bucket-versioning --bucket "$LAB_STATE_BUCKET" \
    --expected-bucket-owner "$LAB_ACCOUNT_ID" --query Status --output text)"
  [ "$versioning" = Enabled ] || die "Enable versioning on the existing state bucket."
  location="$(aws s3api get-bucket-location --bucket "$LAB_STATE_BUCKET" \
    --expected-bucket-owner "$LAB_ACCOUNT_ID" --query LocationConstraint --output text)"
  [ "$location" != None ] || location=us-east-1
  [ "$location" != EU ] || location=eu-west-1
  [ "$location" = "$LAB_REGION" ] || die "Use a same-region state bucket for this lab."
}
