# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

output "job" {
  value       = var.job_name
  description = "ID of the job; the ACL policy of the same name is bound to it."
}

output "notes" {
  value       = <<-EOT
    norca-gitops "${var.job_name}" in namespace ${rigger.namespace}: driver ${var.driver}, Bindings of ${var.namespace == "*" ? "every namespace" : "the namespace ${var.namespace}"}${local.leader_election ? ", instances: ${var.count}, leader election over the Variable ${local.lease_path} of the namespace ${var.lease_namespace}" : ""}.

    It runs the gitops.norca.io/Binding objects:
      kind      = "gitops.norca.io/Binding"
      name      = "shop"
      namespace = "team-a"
      spec {
        repository {
          url         = "https://git.example.com/team-a/shop.git"
          branch      = "main"
          auth_secret = "gitops/shop/repo"
        }
        tokens {
          default = "gitops/shop/token"
        }
      }

    The operator itself only reads: every apply goes with the token of the
    secret the Binding names (item "token"). The secrets are in the namespace
    of the Binding, below gitops/<name of the Binding>/ or gitops/shared/.

    The webhook of the forges is POST /webhook (or /v1/gitops/webhook) on the
    service "${var.job_name}"; its check /healthz/leader passes the leader only.
      norca object list -namespace "*" gitops.norca.io/Binding
  EOT
  description = "How to use the operator."
}
