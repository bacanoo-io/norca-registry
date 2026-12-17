# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The Prometheus statistics of both link Envoys: the services
# region-link-metrics (inbound group) and region-link-out-metrics (outbound
# group), tagged metrics, on dynamic ports. The otel-collector module scrapes
# them with
#   region_link_metrics_services = ["region-link-metrics", "region-link-out-metrics"]
# and the namespace of this release in its discovery_namespaces. Region us,
# as in two-regions-us.vars.hcl.
metrics_enabled = true

exports = [
  { name = "db", service = "postgres", peers = ["eu"] },
]

imports = [
  { peer = "eu", service = "api", addresses = ["gw1.eu.example.net:8443", "gw2.eu.example.net:8443"] },
]
