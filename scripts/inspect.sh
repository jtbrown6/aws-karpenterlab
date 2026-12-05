#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
need aws jq kubectl
load_config
check_cluster
kubectl --request-timeout=20s get nodes -o wide -L eks.amazonaws.com/nodegroup,karpenter.sh/nodepool
kubectl --request-timeout=20s get nodepools,ec2nodeclasses,nodeclaims
kubectl --request-timeout=20s get pods -n lab-app -o wide
kubectl --request-timeout=20s get events -n lab-app --sort-by=.lastTimestamp
kubectl --request-timeout=20s logs -n karpenter deployment/karpenter --tail=35
aws ec2 describe-instances --filters "Name=tag:Lab,Values=$LAB_NAME" \
  Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down \
  --query 'Reservations[].Instances[].{Instance:InstanceId,AMI:ImageId,State:State.Name,Type:InstanceType,AZ:Placement.AvailabilityZone}' \
  --output table
