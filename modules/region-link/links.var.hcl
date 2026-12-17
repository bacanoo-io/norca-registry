# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The link table, one Variable per direction that has links:
# nomad/jobs/<job>/inbound and nomad/jobs/<job>/outbound, the paths the tasks
# of the inbound and the outbound group read by their workload identity,
# without an ACL policy. Items: listeners (the LDS file) and clusters (the
# CDS file) of the direction's link Envoy. They are Variables and not a part
# of the job, so that a link change (a peer, an export, an import, a gateway
# address) re-renders only the files of local/envoy/xds, which Envoy applies
# while running: no allocation is replaced, and the connections of the
# other links stay. Rigger writes the Variables before the job.
variable "links" {
  for_each = local.link_variables

  path  = each.value.path
  items = each.value.items
}
