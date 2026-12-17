# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# OpenObserve over plain HTTP, PostgreSQL with TLS but unverified, the
# metrics of other components off except the region links in the namespace
# edge (the region-link module with metrics_enabled), OTLP on other ports.
openobserve_tls              = "none"
postgres_tls                 = "require"
forgejo_metrics_enabled      = false
consul_metrics_enabled       = false
nats_metrics_enabled         = false
region_link_metrics_services = ["region-link-metrics", "region-link-out-metrics"]
discovery_namespaces         = ["default", "edge"]
otlp_grpc_port               = 14317
otlp_http_port               = 14318
