#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
need aws jq kubectl helm terragrunt
load_config
check_cluster
[ "${1:-}" = "$LAB_NAME" ] || die "Pass the exact lab cluster name to confirm removal."

# Disable the GitHub webhook and stop its local tunnel before running this.
remove_release() {
  local namespace="$1" release="$2" releases
  releases="$(helm list --all -n "$namespace" -o json)"
  if jq -e --arg release "$release" 'any(.[]; .name == $release)' <<<"$releases" >/dev/null; then
    helm uninstall "$release" -n "$namespace" --wait --timeout 5m
  fi
}

remove_release atlantis atlantis
kubectl --request-timeout=30s delete namespace atlantis --ignore-not-found --wait=false
kubectl --request-timeout=30s delete pod impossible -n lab-app --ignore-not-found --wait=false
remove_release lab-app lab-app
kubectl --request-timeout=30s delete namespace lab-app --ignore-not-found --wait=false

crds="$(kubectl --request-timeout=20s get crd -o name)"
if grep -Fxq customresourcedefinition.apiextensions.k8s.io/nodeclaims.karpenter.sh <<<"$crds"; then
  objects="$(kubectl --request-timeout=20s get nodepools,ec2nodeclasses,nodeclaims -o name)"
  if [ -n "$objects" ]; then
    kubectl -n karpenter rollout status deployment/karpenter --timeout=2m
    # Use the state owner so Terraform state and the live objects stay in sync.
    (cd "$ROOT/live/karpenter" && terragrunt run -- destroy -lock-timeout=30s)
    objects="$(kubectl --request-timeout=20s get nodepools,ec2nodeclasses,nodeclaims -o name)"
    [ -z "$objects" ] || die "NodePool, NodeClass or NodeClaim remains. Inspect finalizers and controller logs."
  fi
fi

vpc="$(jq -er .vpc_id "$LAB_OUTPUTS_FILE")"
for attempt in {1..24}; do
  workers="$(aws ec2 describe-instances --filters "Name=vpc-id,Values=$vpc" \
    "Name=tag-key,Values=karpenter.sh/nodepool" \
    Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down \
    --query 'Reservations[].Instances[].InstanceId' --output json)"
  [ "$workers" = '[]' ] && break
  printf 'Waiting for workers %s\n' "$workers"
  sleep 10
done
[ "$workers" = '[]' ] || die "Worker instances remain. Keep Karpenter and IAM in place and investigate."
remove_release karpenter karpenter
remove_release karpenter karpenter-crd
printf 'Cluster-side cleanup complete. Review the IAM fixture and AWS infrastructure destroy plans next.\n'
