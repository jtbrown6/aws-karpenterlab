#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
need aws jq
load_config
check_account
[ -s "$LAB_OUTPUTS_FILE" ] || die "Save lab outputs before deleting the infrastructure for association-based checks."
vpc="$(jq -er .vpc_id "$LAB_OUTPUTS_FILE")"
jq -e --arg name "$LAB_NAME" --arg account "$LAB_ACCOUNT_ID" --arg region "$LAB_REGION" \
  '.name == $name and .account_id == $account and .region == $region' "$LAB_OUTPUTS_FILE" >/dev/null ||
  die "Saved outputs belong to a different lab."

remaining=0
report() {
  local title="$1" result
  shift
  result="$(aws "$@" --output json)" || die "Could not verify $title."
  if jq -e 'length > 0' <<<"$result" >/dev/null; then
    printf '%s\n%s\n' "$title" "$result"
    remaining=1
  fi
}
tag="Name=tag:Lab,Values=$LAB_NAME"
vpc_filter="Name=vpc-id,Values=$vpc"
report 'EKS clusters' eks list-clusters --query "clusters[?@=='$LAB_NAME']"
report 'VPC by recorded ID' ec2 describe-vpcs --filters "Name=vpc-id,Values=$vpc" --query 'Vpcs[].VpcId'
report 'EC2 instances by VPC' ec2 describe-instances --filters "$vpc_filter" \
  Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down --query 'Reservations[].Instances[].InstanceId'
report 'EC2 instances by tag' ec2 describe-instances --filters "$tag" \
  Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down --query 'Reservations[].Instances[].InstanceId'
report 'EBS volumes' ec2 describe-volumes --filters "$tag" --query 'Volumes[].VolumeId'
report 'EBS snapshots' ec2 describe-snapshots --owner-ids self --filters "$tag" --query 'Snapshots[].SnapshotId'
report 'Elastic IPs' ec2 describe-addresses --filters "$tag" --query 'Addresses[].AllocationId'
report 'Network interfaces' ec2 describe-network-interfaces --filters "$vpc_filter" --query 'NetworkInterfaces[].NetworkInterfaceId'
report 'NAT gateways' ec2 describe-nat-gateways --filter "$vpc_filter" Name=state,Values=pending,available,deleting --query 'NatGateways[].NatGatewayId'
report 'VPC endpoints' ec2 describe-vpc-endpoints --filters "$vpc_filter" --query 'VpcEndpoints[].VpcEndpointId'
report 'Load balancers' elbv2 describe-load-balancers --query "LoadBalancers[?VpcId=='$vpc'].LoadBalancerName"
report 'Classic load balancers' elb describe-load-balancers --query "LoadBalancerDescriptions[?VPCId=='$vpc'].LoadBalancerName"
report 'Launch templates by lab prefix' ec2 describe-launch-templates --filters "Name=launch-template-name,Values=$LAB_NAME-*" --query 'LaunchTemplates[].LaunchTemplateName'
report 'Karpenter launch templates by cluster tag' ec2 describe-launch-templates \
  --filters "Name=tag:kubernetes.io/cluster/$LAB_NAME,Values=owned" --query 'LaunchTemplates[].LaunchTemplateName'
report 'EventBridge rules' events list-rules --name-prefix "$LAB_NAME-" --query 'Rules[].Name'
report 'SQS queues' sqs list-queues --queue-name-prefix "$LAB_NAME-" --query 'QueueUrls || `[]`'
report 'EKS CloudWatch log groups' logs describe-log-groups --log-group-name-prefix "/aws/eks/$LAB_NAME/" --query 'logGroups[].logGroupName'
report 'IAM roles' iam list-roles --query "Roles[?starts_with(RoleName, '$LAB_NAME-')].RoleName"
report 'IAM policies' iam list-policies --scope Local --query "Policies[?starts_with(PolicyName, '$LAB_NAME-')].PolicyName"
report 'Instance profiles' iam list-instance-profiles --query "InstanceProfiles[?starts_with(InstanceProfileName, '${LAB_NAME}_') || starts_with(InstanceProfileName, '$LAB_NAME-')].InstanceProfileName"
[ "$remaining" = 0 ] || die "One or more lab-associated resources remain."
printf 'No resources were found in the checked lab inventory. Retain your external bucket and protected run records as intended.\n'
