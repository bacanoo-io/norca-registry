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

exports = [
  { name = "db", service = "postgres", peers = ["eu"] },
]

imports = [
  # eu's link gateways: the nodes of its inbound group, on its link port.
  { peer = "eu", service = "api", addresses = ["gw1.eu.example.net:8443", "gw2.eu.example.net:8443"] },
]

# eu runs its release in the namespace default, with the job region-link and
# the groups inbound and outbound: the defaults of namespace, job,
# inbound_group and outbound_group. Its trust domain is eu.norca, the
# default for the region name eu.
peers = {
  eu = {
    # Placeholder: a throwaway self-signed certificate, not the roots of a
    # region. Put the output of `norca mtls roots -pem` in region eu here.
    ca_bundle = <<-EOT
      -----BEGIN CERTIFICATE-----
      MIIBxzCCAW2gAwIBAgIUaGahGuqtVTDkna8fEguHbI7FiI8wCgYIKoZIzj0EAwIw
      OTE3MDUGA1UEAwwuZXhhbXBsZSBwbGFjZWhvbGRlciwgbm90IGEgQ0Egb2YgYSBy
      ZWdpb24gKGV1KTAeFw0yNjEyMTcxMjQzNDVaFw0zNjEyMTQxMjQzNDVaMDkxNzA1
      BgNVBAMMLmV4YW1wbGUgcGxhY2Vob2xkZXIsIG5vdCBhIENBIG9mIGEgcmVnaW9u
      IChldSkwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAAT4Z7l4GhuMgduZGDU6Kdb/
      JRvo5LKSnJdBNVeWH7Ch6gkP2d3kxJe5mDTJZkswUOJqVxW1ZADUrUw16D63x7CF
      o1MwUTAdBgNVHQ4EFgQULYkZzR/VR0DfXl2EvjQm3bOUnX8wHwYDVR0jBBgwFoAU
      LYkZzR/VR0DfXl2EvjQm3bOUnX8wDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjOPQQD
      AgNIADBFAiEAqW6nEyfKgKyIaXdRPWGF0UlQfyNGJr+cfq+GQ81BOjgCIB01Mm+/
      3/HMhOhG28pcdNPqHlTBtsNTuC1Gf+BwkcQW
      -----END CERTIFICATE-----
    EOT
  }
}
