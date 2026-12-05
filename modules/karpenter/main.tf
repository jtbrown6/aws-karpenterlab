terraform {
  required_version = "= 1.17.3"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "= 3.6.0"
    }
  }
}

variable "ami_alias" {
  type        = string
  nullable    = false
  description = "A versioned EKS-optimized AL2023 alias verified by scripts/ami-releases.sh."
  validation {
    condition     = can(regex("^al2023@v[0-9]{8}$", var.ami_alias))
    error_message = "Use the verified older AL2023 alias for the first deployment."
  }
}

variable "lab" {
  type = object({
    name              = string
    worker_role       = string
    security_group_id = string
    tags              = map(string)
  })
}

variable "capacity_types" {
  type    = list(string)
  default = ["on-demand"]
  validation {
    condition = (
      length(var.capacity_types) > 0 &&
      alltrue([for kind in var.capacity_types : contains(["on-demand", "spot"], kind)])
    )
    error_message = "Choose on-demand, spot, or both."
  }
}

provider "kubernetes" {
  # Set KUBE_CONFIG_PATH to the dedicated kubeconfig from cluster-env.sh.
}

resource "kubernetes_manifest" "node_class" {
  manifest = {
    apiVersion = "karpenter.k8s.aws/v1"
    kind       = "EC2NodeClass"
    metadata   = { name = "weekend" }
    spec = {
      amiSelectorTerms           = [{ alias = var.ami_alias }]
      role                       = var.lab.worker_role
      subnetSelectorTerms        = [{ tags = { "karpenter.sh/discovery" = var.lab.name } }]
      securityGroupSelectorTerms = [{ id = var.lab.security_group_id }]
      associatePublicIPAddress   = true
      metadataOptions = {
        httpEndpoint            = "enabled"
        httpTokens              = "required"
        httpPutResponseHopLimit = 1
      }
      blockDeviceMappings = [{
        deviceName = "/dev/xvda"
        ebs = {
          volumeSize          = "20Gi"
          volumeType          = "gp3"
          encrypted           = true
          deleteOnTermination = true
        }
      }]
      tags = var.lab.tags
    }
  }
}

resource "kubernetes_manifest" "node_pool" {
  manifest = {
    apiVersion = "karpenter.sh/v1"
    kind       = "NodePool"
    metadata   = { name = "weekend" }
    spec = {
      limits = { cpu = "6", memory = "24Gi" }
      disruption = {
        consolidationPolicy = "WhenEmpty"
        consolidateAfter    = "60s"
        budgets             = [{ nodes = "1" }]
      }
      template = {
        metadata = { labels = { "lab.aws-kubernetes/role" = "exercise" } }
        spec = {
          expireAfter = "Never"
          nodeClassRef = {
            group = "karpenter.k8s.aws"
            kind  = "EC2NodeClass"
            name  = kubernetes_manifest.node_class.manifest.metadata.name
          }
          taints = [{ key = "lab.aws-kubernetes/role", value = "exercise", effect = "NoSchedule" }]
          requirements = [
            { key = "kubernetes.io/arch", operator = "In", values = ["amd64"] },
            { key = "kubernetes.io/os", operator = "In", values = ["linux"] },
            { key = "karpenter.sh/capacity-type", operator = "In", values = var.capacity_types },
            { key = "node.kubernetes.io/instance-type", operator = "In", values = ["m6i.large", "m6a.large"] },
          ]
        }
      }
    }
  }
}
