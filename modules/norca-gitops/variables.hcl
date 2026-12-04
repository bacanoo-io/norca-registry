# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# ---------------------------------------------------------------------------
# Operator job
# ---------------------------------------------------------------------------

variable "job_name" {
  description = "Name of the operator job. The ACL policy of the operator is bound to it."
  type        = string
  default     = "norca-gitops"

  validation {
    pattern = "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,62}$"
  }
}

variable "datacenters" {
  description = "Datacenters of the operator job. Name at least two, or a pattern, so the operator is placed again when its node or datacenter is lost."
  type        = list(string)
  default     = ["*"]

  validation {
    min_items = 1
    item {
      min_length = 1
    }
  }
}

variable "node_pool" {
  description = "Node pool of the operator job. Whatever the pool, it never runs on a node the node scaling operator created (meta norca.instance): such a node can be removed under it."
  type        = string
  default     = "default"

  validation {
    min_length = 1
  }
}

variable "count" {
  description = "Instances of the operator. More than one run on different nodes with leader election: one of them runs the Bindings, the others are standbys that take over when it is lost."
  type        = number
  default     = 1

  validation {
    integer = true
    min     = 1
    max     = 5
  }
}

variable "leader_election" {
  description = "Run the operator with leader election (-leader-election): the instances share a lease, the Variable controller-lease/norca-gitops in lease_namespace, and only the one that holds it runs the Bindings. Always on with more than one instance (count). Turn it on for one instance too where an allocation that was lost but still runs must not apply beside its replacement. The ACL policy of the module then grants the lease."
  type        = bool
  default     = false
}

variable "driver" {
  description = "Task driver of the operator: exec or raw_exec (the binary installed on the nodes, in the chroot of exec below /usr; raw_exec only with allow_raw_exec_nodes), docker (an image with the binary), or mock_driver (tests on dev agents only)."
  type        = string
  default     = "exec"

  validation {
    one_of = ["raw_exec", "exec", "docker", "mock_driver"]
  }

}

variable "allow_raw_exec_nodes" {
  description = "Let the job run on nodes where the raw_exec driver is enabled, and with driver = raw_exec. Off by default (review finding JOG-19): a raw_exec task, or alloc-node-exec, on such a node runs as the user of the agent and reads the secrets directory of every allocation of the node, so the workload identity token of this job and the ACL policies bound to it. Without it the job keeps off nodes whose attribute driver.raw_exec is set, and the module refuses driver = raw_exec (the rule raw_exec). Turn it on only where every token that may place raw_exec work or use alloc-node-exec on those nodes may hold the policies of the operator anyway (a lab, a single-tenant cluster)."
  type        = bool
  default     = false
}

variable "binary" {
  description = "Path of the norca-gitops binary on the nodes (raw_exec, exec). Build it in a norca-deployer checkout with bacanoo-io/norca checked out beside it (../norca, where go.mod takes the Norca API and controller SDK from), with: go build -o norca-gitops ./cmd/norca-gitops"
  type        = string
  default     = "/usr/local/bin/norca-gitops"
}

variable "image" {
  description = "Container image with the norca-gitops binary as its entrypoint (docker)."
  type        = string
  default     = ""
}

variable "cpu" {
  description = "CPU of the operator, in MHz."
  type        = number
  default     = 200

  validation {
    integer = true
    min     = 20
  }
}

variable "memory" {
  description = "Memory of the operator, in MB. The operator clones the repositories of the Bindings into memory: size it with the largest of them."
  type        = number
  default     = 256

  validation {
    integer = true
    min     = 64
  }
}

variable "log_level" {
  description = "Log level of the operator."
  type        = string
  default     = "info"

  validation {
    one_of = ["debug", "info", "warn", "error"]
  }

}

variable "port" {
  description = "Static port of the endpoints of the operator (/webhook, /healthz, /healthz/leader, /metrics) on the node. 0: a dynamic port, which the service norca-gitops names. Set one where the forges' webhooks reach the node by a fixed address (a route to the service is the other way)."
  type        = number
  default     = 0

  validation {
    integer = true
    min     = 0
    max     = 65535
  }
}

# ---------------------------------------------------------------------------
# The operator
# ---------------------------------------------------------------------------

variable "namespace" {
  description = "Namespace of the Binding objects the operator runs (-namespace): a namespace, or * for every namespace. The ACL policy of the module grants the Bindings of this namespace only."
  type        = string
  default     = "*"

  validation {
    pattern = "^(\\*|[a-zA-Z0-9-]{1,128})$"
  }
}

variable "workbook_namespace" {
  description = "The only namespace whose Bindings may be workbook bindings (-workbook-namespace): a workbook binding writes into many namespaces. With a single served namespace (namespace), workbook Bindings are served only when this is that namespace too."
  type        = string
  default     = "norca-system"

  validation {
    pattern = "^[a-zA-Z0-9-]{1,128}$"
  }
}

variable "workers" {
  description = "Bindings reconciled at once (-workers)."
  type        = number
  default     = 2

  validation {
    integer = true
    min     = 1
    max     = 64
  }
}

variable "resync" {
  description = "Time between two full looks at every Binding (-resync). More than zero."
  type        = string
  default     = "10m"

  validation {
    pattern = "^0*[1-9][0-9]*(s|m|h)$"
  }
}

variable "lease_namespace" {
  description = "Namespace of the Variable of the leader election lease (-lease-namespace), with leader election."
  type        = string
  default     = "norca-system"

  validation {
    pattern = "^[a-zA-Z0-9-]{1,128}$"
  }
}

variable "allow_file_urls" {
  description = "Take Bindings whose repository is a file:// URL or a local path (-allow-file-urls): a Git repository on the operator's node, which every author of a Binding may then read (all of the node with driver = raw_exec). Off by default: such a Binding is Degraded. Turn it on only where every repository on the nodes may be read by the authors of Bindings (a lab)."
  type        = bool
  default     = false
}

# ---------------------------------------------------------------------------
# Kind and admission
# ---------------------------------------------------------------------------

variable "binding_kind_enabled" {
  description = "Register the gitops.norca.io/Binding object kind. Disable it if another release of this module registers the kind."
  type        = bool
  default     = true
}

variable "acl_policy_enabled" {
  description = "Install the ACL policy of the operator, bound to its job. Disable it on agents without ACLs (dev agents), where policies can't be written."
  type        = bool
  default     = true
}

# ---------------------------------------------------------------------------
# Rules
# ---------------------------------------------------------------------------

rule "image" {
  condition     = var.driver != "docker" || var.image != ""
  error_message = "image is required when driver is docker."
}

rule "raw_exec" {
  condition     = var.driver != "raw_exec" || var.allow_raw_exec_nodes
  error_message = "driver = \"raw_exec\" needs allow_raw_exec_nodes = true, as the job would then run on a node with the raw_exec driver, where a raw_exec task or alloc-node-exec reads its identity token (review finding JOG-19). Use driver = \"exec\" or \"docker\", or set allow_raw_exec_nodes = true knowingly."
}
