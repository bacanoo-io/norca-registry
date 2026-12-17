# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# Envoy installed on the nodes instead of an image: the exec driver runs
# envoy_binary in the network namespace of each group. Region eu, importing
# us's db (see two-regions-eu.vars.hcl for the whole link).
envoy_driver    = "exec"
envoy_binary    = "/usr/local/bin/envoy"
envoy_log_level = "warning"
envoy_resources = { cpu = 300, memory = 192 }

# exports has no default: [] for a region that only imports.
exports = []

imports = [
  { peer = "us", service = "db", local_name = "postgres-us", addresses = ["gw1.us.example.net:8443"] },
]
