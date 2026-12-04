# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

locals {
  mock   = var.driver == "mock_driver"
  docker = var.driver == "docker"

  # Leader election: asked for, or there are several instances, which must
  # not all run the Bindings. The lease is the Variable
  # controller-lease/<the name of the controller>, norca-gitops, in
  # lease_namespace.
  leader_election = var.leader_election || var.count > 1
  lease_path      = "controller-lease/norca-gitops"

  # The namespaces with a block in the ACL policy: the namespace of the
  # Bindings, and the one of the lease when that is another. The block of a
  # namespace by name takes the place of the "*" block for that namespace, so
  # the block of the lease carries the rules of the Bindings too when they
  # are served in every namespace (bindings), and no more.
  policy_namespaces = concat(
    [{
      namespace = var.namespace
      bindings  = true
      lease     = local.leader_election && var.lease_namespace == var.namespace
    }],
    local.leader_election && var.lease_namespace != var.namespace ? [{
      namespace = var.lease_namespace
      bindings  = var.namespace == "*"
      lease     = true
    }] : [],
  )

  # The flags of the operator. The listen address is the port http of the
  # group network.
  args = concat(
    [
      "-namespace", var.namespace,
      "-workbook-namespace", var.workbook_namespace,
      "-workers", tostring(var.workers),
      "-resync", var.resync,
    ],
    local.leader_election ? ["-leader-election", "-lease-namespace", var.lease_namespace] : [],
    [
      "-listen", ":${runtime_env("NORCA_PORT_http")}",
      "-log-level", var.log_level,
    ],
    var.allow_file_urls ? ["-allow-file-urls"] : [],
  )
}
