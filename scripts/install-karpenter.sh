#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
need aws jq helm kubectl
load_config
check_cluster
queue="$(jq -er .interruption_queue "$LAB_OUTPUTS_FILE")"
kubectl wait --for=condition=Ready node -l lab.aws-kubernetes/role=baseline --timeout=5m
kubectl -n kube-system rollout status deployment/coredns --timeout=5m
kubectl -n kube-system rollout status daemonset/eks-pod-identity-agent --timeout=5m
helm upgrade --install karpenter-crd oci://public.ecr.aws/karpenter/karpenter-crd \
  --namespace karpenter --create-namespace --version "$KARPENTER_VERSION" --wait --timeout 5m
kubectl wait --for=condition=Established --timeout=90s \
  crd/ec2nodeclasses.karpenter.k8s.aws crd/nodepools.karpenter.sh crd/nodeclaims.karpenter.sh
helm upgrade --install karpenter oci://public.ecr.aws/karpenter/karpenter \
  --namespace karpenter --version "$KARPENTER_VERSION" --skip-crds --wait --timeout 5m \
  --values "$ROOT/helm/karpenter.yaml" --set-string "settings.clusterName=$LAB_NAME" \
  --set-string "settings.interruptionQueue=$queue"
kubectl -n karpenter get pods -o wide
