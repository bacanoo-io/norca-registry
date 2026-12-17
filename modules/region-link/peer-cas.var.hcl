# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The CA bundles of the peers, one item per peer region: public, not
# secret. They are a Variable and not a part of the job, so that a new
# bundle (a peer's CA rotation) re-renders only the CA files of the link
# tasks, which Envoy reads again without a restart, and replaces no
# allocation. nomad/jobs/<job> is the path the tasks of the job read by
# their workload identity, without an ACL policy.
variable "peer-cas" {
  path  = local.peer_ca_variable
  items = { for p, v in var.peers : p => v.ca_bundle }
}
