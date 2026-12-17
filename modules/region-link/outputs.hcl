# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

output "export_chains" {
  value       = local.export_chains
  description = "One link per export and peer: the export, the peer region (lower case), the SNI name the peer calls it by (<export>.<peer>.<this region>.link), the link SPIFFE ID of the peer's outbound group it admits, and the local port of the export."
}

output "import_routes" {
  value       = local.import_routes
  description = "One route per import: the peer region (lower case), the service it exports, the local service name, its mTLS name (<local name>.service.<namespace>.<region>.norca, the SNI name its consumers send to the port imports), the link SNI name (<service>.<this region>.<peer>.link), the peer's link gateway addresses, the link SPIFFE ID of the peer's inbound group it verifies, and the connection attempts of a link (always three: the number is part of the import's filter chain and must not change with the addresses)."
}

output "link_trust_domain" {
  value       = local.link_trust_domain
  description = "The link trust domain of this region and of each peer region: <lower-case region>.link, under the region link CA."
}

output "peer_spiffe_outbound" {
  value       = local.peer_spiffe_outbound
  description = "The link SPIFFE ID of each peer's link client (its outbound group), which this region admits."
}

output "peer_spiffe_inbound" {
  value       = local.peer_spiffe_inbound
  description = "The link SPIFFE ID of each peer's link gateway (its inbound group), which this region verifies when it calls."
}

output "inbound_envoy_config" {
  value       = local.envoy_bootstrap.inbound
  description = "For review (rigger module render) and the tests: the bootstrap of the inbound link Envoy, which its task writes as local/envoy/inbound.json: the node, LDS and CDS from the files of local/envoy/xds, and with metrics_enabled the admin interface and the metrics listener."
}

output "outbound_envoy_config" {
  value       = local.envoy_bootstrap.outbound
  description = "For review (rigger module render) and the tests: the bootstrap of the outbound link Envoy, which its task writes as local/envoy/outbound.json: the node, LDS and CDS from the files of local/envoy/xds, and with metrics_enabled the admin interface and the metrics listener."
}

output "link_tables" {
  value       = local.link_tables
  description = "For review and the tests: per direction with links, the LDS (listeners) and CDS (clusters) resources of its link Envoy, as the Variable nomad/jobs/<job_name>/<direction> holds them; @@NORCA_TASK_DIR@@ and @@NORCA_SECRETS_DIR@@ are the task's directories, which the templates fill in."
}

output "link_variables" {
  value       = { for d, v in local.link_variables : d => v.path }
  description = "The path of the Variable of each direction with links: nomad/jobs/<job_name>/inbound and nomad/jobs/<job_name>/outbound, which the tasks of the group read by their workload identity."
}

output "envoy_link_cert_secret" {
  value       = local.envoy_link_cert_secret
  description = "For review and the tests: the SDS file of the link certificate, local/envoy/sds-link-cert.json: the certificate (leaf and intermediate) and key of the mtls hook, read again when their directory changes."
}

output "envoy_link_bundle_secret" {
  value       = local.envoy_link_bundle_secret
  description = "For review and the tests: the SDS file of the link bundle, local/envoy/sds-link-bundle.json: the root of the region link CA, read again when its directory changes."
}

output "envoy_cert_secret" {
  value       = local.envoy_cert_secret
  description = "For review and the tests: the outbound group's SDS file of the workload certificate, local/envoy/sds-cert.json, which the imports listener serves to the mesh clients: the certificate and key of the mtls hook, read again when their directory changes."
}

output "envoy_bundle_secret" {
  value       = local.envoy_bundle_secret
  description = "For review and the tests: the outbound group's SDS file of the region's workload bundle, local/envoy/sds-bundle.json, which the mesh clients' certificates chain to: the bundle of the mtls hook, read again when its directory changes."
}
