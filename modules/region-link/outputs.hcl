# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

output "export_chains" {
  value       = local.export_chains
  description = "One link per export and peer: the export, the peer region, the SNI name the peer calls it by (<export>.<peer>.<this region>.link), the peer's CA file and the local port of the export."
}

output "import_routes" {
  value       = local.import_routes
  description = "One route per import: the peer region, the service it exports, the local service name, its local port, the SNI name (<service>.<this region>.<peer>.link), the peer's link gateway addresses and CA file."
}

output "peer_trust_domain" {
  value       = local.peer_trust_domain
  description = "The trust domain of each peer region."
}

output "peer_spiffe_outbound" {
  value       = local.peer_spiffe_outbound
  description = "The SPIFFE ID of each peer's link client (its outbound group), which this region admits."
}

output "peer_spiffe_inbound" {
  value       = local.peer_spiffe_inbound
  description = "The SPIFFE ID of each peer's link gateway (its inbound group), which this region verifies when it calls."
}
