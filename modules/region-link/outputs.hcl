# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

output "export_chains" {
  value       = local.export_chains
  description = "One link per export and peer: the export, the peer region, the SNI name the peer calls it by (<export>.<peer>.<this region>.link), the peer's CA file and the local port of the export."
}

output "import_routes" {
  value       = local.import_routes
  description = "One route per import: the peer region, the service it exports, the local service name, its local port, the SNI name (<service>.<this region>.<peer>.link), the peer's link gateway addresses and CA file, and the connection attempts of a link (one per address, at most three; three when an address is a DNS name)."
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

output "inbound_envoy_config" {
  value       = local.envoy_inbound
  description = "For review (rigger module render) and the tests: the configuration of the inbound link Envoy, which its task writes as local/envoy/inbound.json: the link listener with one filter chain per export and peer, and a cluster per export; with metrics_enabled the admin interface and the metrics listener."
}

output "outbound_envoy_config" {
  value       = local.envoy_outbound
  description = "For review (rigger module render) and the tests: the configuration of the outbound link Envoy, which its task writes as local/envoy/outbound.json: a listener on 127.0.0.1 and the local port of each import, and a cluster per import to the peer's link gateways over mTLS; with metrics_enabled the admin interface and the metrics listener."
}

output "envoy_cert_secret" {
  value       = local.envoy_sds_cert
  description = "For review (rigger module render) and the tests: the SDS file of the workload certificate of a link Envoy, local/envoy/sds-cert.json: the certificate and key of the mtls hook, read again when their directory changes."
}

output "peer_ca_secrets" {
  value       = local.envoy_peer_ca_secret
  description = "For review (rigger module render) and the tests: per peer, the SDS file of its CA bundle, local/envoy/peer-ca-<peer>.json: the bundle's file local/peers/<peer>.pem (written from the Variable nomad/jobs/<job_name>), read again when the directory of the bundles changes."
}

output "peer_ca_variable" {
  value       = local.peer_ca_variable
  description = "The path of the Variable with the peers' CA bundles, one item per peer: the job's own path, which its tasks read by their workload identity."
}
