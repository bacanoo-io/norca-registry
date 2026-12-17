# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# Region us, one side of a link with region eu (two-regions-eu.vars.hcl is
# the other side). Install it in us's cluster, in the namespace default:
#   NORCA_ADDR=<a server of us> norca rigger install norca/region-link \
#     --name region-link -f two-regions-us.vars.hcl
#
# us exports its PostgreSQL to eu as db; eu's link reaches it with the SNI
# name db.eu.us.link. us imports eu's export api as the local service eu-api
# (SNI api.us.eu.link at eu's gateways).
#
# Intentions in us: region-link -> postgres (eu's link reaches PostgreSQL),
# and <caller> -> eu-api for each local service that calls eu's api through
# an upstream of its sidecar (service = "eu-api").
#
# Both regions have the region link CA installed (the deployer's
# region_links, or norca mtls link-ca): no CA is given here, and eu runs its
# release with the default namespace, job and groups, so peers is not needed.

exports = [
  { name = "db", service = "postgres", peers = ["eu"] },
]

imports = [
  # eu's link gateways: the nodes of its inbound group, on its link port.
  { peer = "eu", service = "api", addresses = ["gw1.eu.example.net:8443", "gw2.eu.example.net:8443"] },
]
