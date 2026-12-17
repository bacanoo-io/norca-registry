# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# Region eu, one side of a link with region us (two-regions-us.vars.hcl is
# the other side). Install it in eu's cluster, in the namespace default:
#   NORCA_ADDR=<a server of eu> norca rigger install norca/region-link \
#     --name region-link -f two-regions-eu.vars.hcl
#
# eu exports its orders API to us as api; us's link reaches it with the SNI
# name api.us.eu.link. eu imports us's export db as the local service us-db
# (SNI db.eu.us.link at us's gateways).
#
# Intentions in eu: region-link -> orders-api (us's link reaches the API),
# and <caller> -> us-db for each local service that calls us's PostgreSQL
# through an upstream of its sidecar (service = "us-db").
#
# Both regions have the region link CA installed (the deployer's
# region_links, or norca mtls link-ca): no CA is given here, and us runs its
# release with the default namespace, job and groups, so peers is not needed.
# Were us's release in the namespace links, eu would add
#   peers = { us = { namespace = "links" } }

exports = [
  { name = "api", service = "orders-api", peers = ["us"] },
]

imports = [
  # us's link gateways; local_name defaults to us-db.
  { peer = "us", service = "db", addresses = ["gw1.us.example.net:8443"] },
]
