# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The permissions of norca-gitops, bound to its job.
#
# The operator only reads. Its client refuses every request that is not a
# GET: the runs, the applies and the marker of the image updates go with the
# tokens of the secrets a Binding names, never with the identity of the job.
# So the policy has no write on jobs, releases, variables or secrets, and
# read-secret only below gitops/; of the federation it only reads.
policy "gitops" {
  enabled = var.acl_policy_enabled

  name        = var.job_name
  description = "Permissions of norca-gitops (bound to its job)"

  rules {
    # The Bindings are namespaced: the operator reads them in the namespace
    # it serves, writes their status and events, and keeps its finalizer on
    # them. A block of a namespace by name takes the place of the "*" block
    # for it and needs a capability of its own, so that the namespace stays
    # allowed and its Variables (the lease) are reachable; list-jobs is the
    # narrowest.
    dynamic "namespace" {
      for_each = local.policy_namespaces
      labels   = [namespace.value.namespace]

      content {
        capabilities = ["list-jobs"]

        # The drift of the releases of a stack (the releases, with their
        # owners, and their drift).
        dynamic "object" {
          for_each = namespace.value.bindings ? [1] : []
          labels   = ["rigger.norca.io/Release"]

          content {
            capabilities = ["read"]
          }
        }

        dynamic "object" {
          for_each = namespace.value.bindings ? [1] : []
          labels   = ["gitops.norca.io/Binding"]

          content {
            capabilities = ["read", "write-status", "write-events", "manage-finalizers"]
          }
        }

        # The secrets a Binding names: below gitops/ of its own namespace.
        # Never read-secret for the whole namespace.
        dynamic "secret" {
          for_each = namespace.value.bindings ? [1] : []
          labels   = ["gitops/*"]

          content {
            capabilities = ["read-secret"]
          }
        }

        # The lease of the leader election: every instance reads it, writes
        # it with check-and-set to take, renew and release the lead, and
        # lists the Variables of its prefix. Never deleted. The operator
        # reads no other Variable: the status of a Binding is in its object,
        # and the marker of the image updates is read with the Binding's token.
        dynamic "variables" {
          for_each = namespace.value.lease ? [1] : []

          content {
            dynamic "path" {
              for_each = ["${local.lease_path}*"]
              labels   = [path.value]

              content {
                capabilities = ["list", "read", "write"]
              }
            }
          }
        }
      }
    }

    # The region of the local agent, and the nodes.
    agent {
      policy = "read"
    }

    node {
      policy = "read"
    }

    # The events of the pointer of the federation (the topic Federation),
    # which make the operator poll the Binding federation of norca-system at
    # once. Only an operator that serves norca-system watches them. Its runs
    # read the pointer and the packages with the Binding's token, not with
    # this identity.
    dynamic "federation" {
      for_each = var.namespace == "*" || var.namespace == "norca-system" ? [1] : []

      content {
        policy = "read"
      }
    }
  }

  job_acl {
    namespace = rigger.namespace
    job_id    = var.job_name
  }
}
