# EKS Karpenter weekend lab

Start with the [lab walkthrough](lab-guide.html). It follows an unschedulable pod
to an EC2 worker, then traces an AMI pull request through this repo.

Use the [Friday–Sunday runbook](weekend-runbook.html) for setup, commands,
verification, troubleshooting, and cleanup. Both HTML files open directly in
your browser. AWS, Kubernetes, DNS, and GitHub changes occur when you run the
relevant steps.

![EKS and Karpenter infographic showing pod scheduling, the GitHub PR preview, and the local AMI rollout](images/karpenter-weekend-infographic.png)

- `infra/` builds and tracks AWS infrastructure and EKS add-ons.
- `live/karpenter/` tracks the desired state of the two Kubernetes resources that
  define the exercise workers. Karpenter tracks the worker instances.
- `live/iam-example/` creates an optional, unattached IAM policy.
- `preview/` uses only Terraform's built-in provider for public GitHub PR previews.
- `charts/lab-app/` is the localhost-accessed sample application.
- `helm/` contains official chart values and a sample Cloudflare route.
- `scripts/` contains read-only preflight and explicit install and cleanup commands.

Initialize the Git repository from this directory. Keep `.lab/` and state
outside version control. Commit the three Terraform provider lockfiles.
