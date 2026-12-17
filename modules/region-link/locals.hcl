# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The link table: what the inbound and outbound groups are built from.
locals {
  # The own region as it is written in the SNI names. The peers write it as
  # a key of their peers, lower case here as there.
  region = lower(rigger.region)

  # The trust domain of a peer: given, or Norca's default of its region
  # name (defaultMTLSTrustDomain): lower case, a character outside
  # [a-z0-9._-] as -, "global" for an empty name, then .norca.
  peer_trust_domain = {
    for p, v in var.peers : p => (
      v.trust_domain != "" ? v.trust_domain :
      "${coalesce(regex_replace(lower(p), "[^a-z0-9._-]", "-"), "global")}.norca"
    )
  }

  # The SPIFFE IDs of a peer's region-link job: the outbound group is the
  # link client this region admits, the inbound group the link gateway this
  # region verifies when it calls.
  peer_spiffe_outbound = {
    for p, v in var.peers : p => "spiffe://${local.peer_trust_domain[p]}/ns/${v.namespace}/job/${v.job}/group/${v.outbound_group}"
  }

  peer_spiffe_inbound = {
    for p, v in var.peers : p => "spiffe://${local.peer_trust_domain[p]}/ns/${v.namespace}/job/${v.job}/group/${v.inbound_group}"
  }

  # The CA bundle of a peer as a file of a link task.
  peer_ca_file = { for p in keys(var.peers) : p => "local/peers/${p}.pem" }

  # The local ports, inside the groups' network namespaces only.
  inbound_mesh_port    = var.local_port_base
  outbound_app_port    = var.local_port_base + 90
  export_upstream_port = { for i, e in var.exports : e.name => var.local_port_base + 1 + i }

  # The SNI of a link names the export, the caller and the receiver:
  # <export>.<caller region>.<receiver region>.link. The receiver has one
  # chain per export and peer, each trusting that peer only.
  export_chains = flatten([
    for e in var.exports : [
      for p in e.peers : {
        export        = e.name
        peer          = p
        sni           = "${e.name}.${lower(p)}.${local.region}.link"
        ca_file       = local.peer_ca_file[p]
        upstream_port = local.export_upstream_port[e.name]
      }
    ]
  ])

  # The default local_name is the same as in the rules
  # import_local_names_unique, import_local_names_are_services and
  # services_distinct.
  import_routes = [
    for i, im in var.imports : {
      peer       = im.peer
      service    = im.service
      local_name = im.local_name != "" ? im.local_name : "${lower(im.peer)}-${im.service}"
      port       = var.local_port_base + 100 + i
      sni        = "${im.service}.${local.region}.${lower(im.peer)}.link"
      addresses  = im.addresses
      ca_file    = local.peer_ca_file[im.peer]
    }
  ]

  import_port = { for r in local.import_routes : r.local_name => r.port }
}

# The own region is a part of every SNI name, as a peer region's key is: at
# most 63 characters, so that an SNI name stays under 255 bytes, and not
# dots only.
check "region_name" {
  condition     = can(regex("^[A-Za-z0-9._-]{1,63}$", rigger.region)) && !can(regex("^\\.+$", rigger.region))
  error_message = "the name of this region is not a region name (letters, digits, '.', '-', '_', at most 63 characters, not dots only): it is a part of the SNI names of the links."
}

check "no_link_to_itself" {
  condition     = !contains([for p in keys(var.peers) : lower(p)], local.region)
  error_message = "peers names the own region: a region links to other regions only."
}
