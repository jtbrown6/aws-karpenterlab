# Prompt: build a small AWS EKS / Karpenter weekend lab

**Prepared:** December 4, 2026  
**Purpose:** copy the prompt below into another AI to request a complete code project and teaching runbook. This file does not provision AWS resources.  
**Related local design:** [ESXi / RKE2 redesign blueprint](2026dec-gpt-il6-design-draft.md)

## Copy everything from here into the other AI

You are helping me build and operate a temporary, small AWS EKS lab over one weekend. Produce the actual code, exact setup instructions, exercises, troubleshooting, and cleanup procedures. I want to understand each operation and maintain the result without an AI assistant.

### My background and why this lab exists

I operate a standalone ESXi home lab with Terraform, Ansible, cloud-init, RKE2, Longhorn, GPUs, GitLab, Helm, and Argo CD. I am redesigning it into shared and production clusters. Shared will host delivery tooling and GPU services; production will have test and production application namespaces. Atlantis is mandatory for my main lab because we use it at work, and I am learning Terragrunt as our work environment moves toward it.

GitLab, Atlantis, Argo CD, LiteLLM, and GPU inference stay in the shared cluster to match work. The devbox is the separate administrative VM; there is no external management VM hosting delivery tools. Maintenance interruptions are acceptable. Home-lab Terraform state will use a long-lived AWS S3 bucket independent of this disposable EKS lab.

My main home-lab exercise is building patched, versioned Ubuntu images and replacing RKE2 workers/control-plane VMs. There is no AWS managed node-group rollout controller on ESXi, so I must coordinate creation, joining, checks, draining, storage evacuation, and retirement myself.

Routine home-lab patching excludes GPU nodes. GPU OS/kernel/driver/runtime updates and VM replacement are separately documented, opt-in maintenance. The home-lab OS target is Ubuntu 26.04 LTS; this does not change this AWS lab's AL2023 worker choice.

At work, I also encounter EKS managed node groups and Karpenter-managed nodes. For managed node groups, I am familiar with finding a new AMI release, changing a release input in env.tf, reviewing a Terraform plan, and applying an update. We are moving toward Terragrunt. I need to understand how Karpenter differs: who creates/deletes instances, which configuration selects the AMI, what initiates replacement, and how disruption is controlled.

This weekend lab is specifically for real Karpenter/AWS behavior. Do not bring the home-lab stack into AWS. Do not add GitLab, Atlantis, Argo, Kargo, Longhorn, GPU instances, a service mesh, custom image builds, or multiple EKS clusters. Terraform is useful here; a Terragrunt wrapper can be an optional small follow-up, not a setup prerequisite.

### First verify current authoritative documentation

Browse current primary sources before generating code. State the research date and cite exact official pages near the decisions they support. Verify:

- EKS versions currently offered in the chosen region and in standard support.
- Compatibility of EKS, Karpenter controller/chart/CRDs, Terraform, AWS provider, relevant modules, Helm, kubectl, and EKS add-ons.
- Current Karpenter v1 APIs and chart installation/upgrade instructions.
- Current controller IAM requirements, node role and node authentication/access entries.
- The supported controller identity method for this design: EKS Pod Identity or IRSA. Choose one, explain it, and implement all prerequisites.
- Current AL2023 AMI selection and discovery, NodePool disruption fields, drift behavior, and interruption handling.
- Actual regional prices for EKS, instances, disks, public IPv4, and any other billed services.

Use current stable documentation matching the chosen release. Avoid silently copying preview documentation, old Provisioner/AWSNodeTemplate examples, obsolete API versions, old IAM policies, or a deprecated installation pattern.

Useful starting points, checked when this prompt was written:

- [Official getting started](https://karpenter.sh/docs/getting-started/getting-started-with-karpenter/)
- [AWS Karpenter best practices](https://docs.aws.amazon.com/eks/latest/best-practices/karpenter.html)
- [NodePools](https://karpenter.sh/docs/concepts/nodepools/)
- [EC2NodeClasses](https://karpenter.sh/docs/concepts/nodeclasses/)
- [NodeClaims](https://karpenter.sh/docs/concepts/nodeclaims/)
- [AMI management](https://karpenter.sh/docs/tasks/managing-amis/)
- [Disruption](https://karpenter.sh/docs/concepts/disruption/)
- [Karpenter compatibility](https://karpenter.sh/docs/upgrading/compatibility/)
- [EKS managed node updates](https://docs.aws.amazon.com/eks/latest/userguide/managed-node-update-behavior.html)
- [EKS pricing](https://aws.amazon.com/eks/pricing/)

Refresh these sources rather than treating December 2026 as the execution date.

### Constraints and defaults

- New, isolated lab resources in one personal AWS account and one region. Default to us-east-1 unless I choose otherwise.
- Standard EKS with a self-managed Karpenter controller; disable EKS Auto Mode. Explain the distinction.
- One small On-Demand managed node group hosts Karpenter and essential system pods. Pin Karpenter to that group so it does not depend on nodes it provisions. One node is acceptable for this disposable lab; acknowledge the controller availability tradeoff and choose a size that actually fits the selected components.
- Karpenter provisions only the additional exercise workers. Terraform must not also own their individual EC2 instances or try to maintain their desired count.
- Prefer x86-64 AL2023, small general-purpose instances, and a narrow verified size allowlist. Exclude GPUs, accelerators, metal, and large instances.
- Begin with On-Demand. Spot and interruption exercises are optional after core exercises pass.
- No permanent application load balancer. Use kubectl port-forward or exec for demonstrations. No Route 53 zone or domain purchase.
- Use a dedicated VPC and at least the subnet/AZ configuration EKS actually requires. Prefer a low-cost design without NAT gateways if workable. Explain public-node/public-IP tradeoffs, required routes, endpoint configuration, and security-group rules.
- Restrict public EKS API access to my current administrative public CIDR where feasible, while providing a working path for nodes. Do not accidentally block bootstrap/node access. Do not expose SSH, a dashboard, or the Kubernetes API universally just to make the tutorial work.
- Give every supported resource a unique lab prefix, owner tag, purpose tag, and expiry timestamp. Provide an inventory of resources that cannot carry those tags.
- Use AWS CLI v2 with an explicit profile and short-lived SSO/role credentials where available. Never request that I paste credentials into chat or commit secrets.
- Prepare code and a cost estimate first. Only create resources if I explicitly ask you to execute it. Do not change unrelated account resources, organization policy, or quotas.

Default planning target: at most USD 50 for a 48-hour run, subject to current prices and my confirmation. This is a planning target, not an assertion that the proposed resources fit it. If your estimate exceeds it, show the cheapest workable alternative before deployment.

Include 8-, 24-, and 48-hour estimates with assumptions, a modest contingency, and citations. Count EKS, baseline EC2, transient Karpenter workers, EBS, IPv4, data transfer, logging, queues, and any endpoints/NAT. Do not assume promotional credits or a free tier. A budget alert is not a spending cap; NodePool limits can also be exceeded temporarily through concurrent provisioning. Explain both practical limits.

### Deliver a runnable project

Produce complete file contents or create the files if working in a repository. Give the final tree and explain the owner of each resource. No "fill in the rest" Terraform, imaginary module outputs, unresolved version placeholders, or unsupported claims of successful deployment.

A reasonable layout is:

~~~text
karpenter-weekendlab/
  README.md
  versions.md
  terraform/
    versions.tf
    providers.tf
    variables.tf
    main.tf
    outputs.tf
    terraform.tfvars.example
  controller/
    values.yaml
  manifests/
    nodeclass.yaml
    nodepool.yaml
  exercises/
    01-scale-out/
    02-scheduling/
    03-consolidation/
    04-ami-drift/
    05-disruption-budget/
    06-spot-optional/
  scripts/
    preflight.sh
    install-controller.sh
    inspect.sh
    cleanup.sh
    verify-cleanup.sh
  .gitignore
~~~

You may simplify this layout. Prefer Terraform for AWS infrastructure, a pinned Helm release for the controller, and explicit kubectl-applied exercise manifests. Define one owner per resource and record resolved configuration. Render environment-specific values from Terraform outputs with a documented script; never write credentials to generated files.

Use a verified current module if it removes boilerplate, but pin it and explain its inputs and generated resources. Avoid one Terraform apply that needs a Kubernetes API or Karpenter CRDs before they exist. Bootstrap in explicit phases with separate validation and teardown ordering.

Include:

1. Exact dependencies and a version table explaining the compatible choices; lock providers and avoid floating module/chart references.
2. Prefer my independently bootstrapped AWS S3 backend with versioning and native lockfiles if it exists, using a dedicated lab state key. Never give the weekend stack ownership of, or destroy, the long-lived homelab state bucket. If the backend does not exist yet, document its separate bootstrap or provide a protected local-state fallback; do not build an elaborate state platform.
3. VPC, subnets/routes, EKS, baseline node group, required add-ons, controller and node IAM, EKS node authorization, discovery tags, and interruption queue/EventBridge resources if enabling interruption handling.
4. A working NodePool/EC2NodeClass with explicit limits, architecture/capacity constraints, pinned AMI selection, and understood disruption defaults.
5. A preflight that checks caller identity, account/region, credentials, existing name conflicts, required quotas, chosen instance availability, version compatibility, and my administrative CIDR.
6. Commands showing what the Terraform plan is expected to contain. Identify account/bootstrap permissions versus the narrower controller runtime policy.
7. Finite waits and diagnostics for each stage, including clean failure/resume behavior. Run shell scripts with clear errors, not unbounded polling.
8. Validation you can actually run, such as formatting/validation and Helm rendering; clearly separate static checks from real AWS/Kubernetes tests.

### Teach through observable exercises

For every exercise give: purpose, starting conditions, exact commands/manifests, expected observable evidence, diagnostic commands, common failures, reset/cleanup, and a short explanation I should be able to give at work.

**Exercise 1: demand-driven provisioning**

Deploy a small workload with meaningful CPU/memory requests and a selector requiring the Karpenter pool. Ensure it cannot just schedule on the baseline managed node. Observe Pending pods, controller decisions, NodeClaim creation, EC2 launch, registration/initialization, and Running pods. Relate a pod, NodeClaim, Kubernetes node, and EC2 instance.

**Exercise 2: scheduling constraints**

Demonstrate labels, taints/tolerations, and at least one affinity or instance-family constraint. Deliberately create an impossible requirement, diagnose it without buying more capacity, then fix it. Explain why scaling pod replicas, increasing resource requests, and selecting an instance type affect provisioning differently.

**Exercise 3: consolidation**

Use a bounded workload that actually produces multiple nodes under the configured allowlist, then reduce demand. Observe consolidation and instance termination. Distinguish empty-node removal from underutilized-node replacement. Include a fallback if the small experiment happens to pack onto one node.

**Exercise 4: AMI patching and drift**

Find two real compatible AL2023 releases for the chosen EKS version. Resolve and record their identifiers; do not invent date aliases or assume an old AMI remains available.

Start with the older supported release, deploy a test workload, update the pinned AMI selection to the newer release, and observe the selected Karpenter version's drift/replacement process. Verify replacement node AMI IDs and workload recovery. If two suitable releases are unavailable, explain the limitation and propose a clearly labeled alternative drift exercise.

Contrast this with the env.tf managed-node-group release update and my ESXi image-release workflow. Explain that Karpenter worker replacement does not upgrade the EKS control plane. Do not use an unpinned latest AMI to trigger an uncontrolled demonstration.

**Exercise 5: disruption and failure handling**

Show a PDB intentionally blocking a voluntary disruption, diagnose the event/condition, and change the workload/PDB safely so replacement can proceed. Distinguish pod budgets, NodePool disruption budgets, and forceful/involuntary termination. Do not claim every disruption mechanism honors the same controls.

Also include one simple failed-launch or failed-scheduling diagnostic that does not require modifying broad IAM policy. Prefer a reversible manifest constraint over breaking the account.

**Exercise 6: optional Spot**

Only after the core lab works, show a small Spot-capable pool with a sufficiently diverse but bounded size/family allowlist and configured interruption handling. Spot availability is not guaranteed.

Explain interruption notice, replacement capacity, and drain timing. Do not describe deleting a node or terminating EC2 directly as a genuine Spot interruption test. If using AWS FIS to simulate one, make it a separately priced opt-in exercise with narrowly scoped targets/roles. A real interruption is not required to finish the weekend.

### Inspection and troubleshooting

Provide a small command reference for pods/events, NodePools, NodeClasses, NodeClaims, Kubernetes nodes/provider IDs, EC2 instances/AMI IDs, controller logs, IAM identity, and interruption queues.

Explain a node that launched but failed registration, a NodeClass that is not Ready, insufficient capacity or quotas, missing discovery tags, node authorization issues, unavailable AMIs, and a drain blocked by PDBs. Distinguish configuration faults from capacity faults.

Explain the controller's launch -> registration -> initialization stages and what evidence belongs to each. Do not use Node Ready as the sole proof that an exercise succeeded.

### Cleanup is part of the runnable result

Design cleanup before deployment:

1. Remove exercise workloads/PDBs that would block voluntary cleanup.
2. Delete the lab's pools/claims in the supported sequence while Karpenter, its IAM, and the cluster API are still available.
3. Wait for owned EC2 workers and dependent storage/network resources to disappear. Diagnose stuck finalizers rather than stripping them by default.
4. Remove Karpenter/controller resources and then destroy Terraform-owned infrastructure in dependency order.
5. Verify by prefix/tags AND EKS/EC2/network associations that no lab instances, clusters, node groups, load balancers, EBS volumes/snapshots, ENIs, public-IP allocations, endpoints/NAT gateways, SQS/EventBridge resources, logs, or other billed dependencies remain.
6. List retained artifacts intentionally, including any state, backup buckets, budget resources, or logs.

The cleanup script must scope itself to this lab and work after a partially failed setup. It must not depend on losing the controller before deleting its workers. Include a manual recovery path when credentials expire or the controller is already gone. Explain any remaining dependency before suggesting a force operation.

Tagging an expiry timestamp does not automatically delete resources. If suggesting a scheduled cleanup mechanism, show its limitations and keep manual cleanup independently usable.

### Teaching format and definition of done

Lead with a small architecture diagram, ownership table, verified version matrix, and cost estimate. Then supply the code and a Friday/Saturday/Sunday plan with explicit stopping points. The core lab should fit one weekend; keep optional work clearly separate.

I should finish able to explain:

- Who owns managed-node-group versus Karpenter-managed instances.
- NodePool, EC2NodeClass, and NodeClaim responsibilities.
- How pod requests/constraints drive capacity.
- What consolidation, drift, expiration, and interruption mean.
- How pinned AMIs are found, promoted, observed, and replaced.
- Why Kubernetes version upgrades, AMI patching, and application releases are separate operations.
- How to investigate a node that never becomes usable.
- Why Terraform apply is not Karpenter's ongoing reconciliation loop.
- How to destroy the lab and verify billing resources are gone.

Do not merely give a conceptual outline. Deliver the complete small project and runbook, report what you actually validated, and identify any account-specific inputs I must supply. Do not provision anything solely because this prompt requests code.
