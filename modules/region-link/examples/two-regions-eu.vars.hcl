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

exports = [
  { name = "api", service = "orders-api", peers = ["us"] },
]

imports = [
  # us's link gateways; local_name defaults to us-db.
  { peer = "us", service = "db", addresses = ["gw1.us.example.net:8443"] },
]

peers = {
  us = {
    # Placeholder: a throwaway self-signed certificate, not the roots of a
    # region. Put the output of `norca mtls roots -pem` in region us here.
    ca_bundle = <<-EOT
      -----BEGIN CERTIFICATE-----
      MIIByDCCAW2gAwIBAgIUNXfcspxNXr1NUNRN17LzBB4tVG8wCgYIKoZIzj0EAwIw
      OTE3MDUGA1UEAwwuZXhhbXBsZSBwbGFjZWhvbGRlciwgbm90IGEgQ0Egb2YgYSBy
      ZWdpb24gKHVzKTAeFw0yNjEyMTcxMjQzNDVaFw0zNjEyMTQxMjQzNDVaMDkxNzA1
      BgNVBAMMLmV4YW1wbGUgcGxhY2Vob2xkZXIsIG5vdCBhIENBIG9mIGEgcmVnaW9u
      ICh1cykwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAAQYhWybuKoH+9Ch/pUi4XtK
      IjZki88U0Nm0EqFEIt4+8+rzgfmBUDHa1BflG17m+BpZmCIMgtvM2ZI5B+mHJ2QQ
      o1MwUTAdBgNVHQ4EFgQU0WgQFYfdn1zTI3n0xBHRaZw9lDowHwYDVR0jBBgwFoAU
      0WgQFYfdn1zTI3n0xBHRaZw9lDowDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjOPQQD
      AgNJADBGAiEApMlGqMWynwkUrLuqFsoMKlxRgv8WQc71LDN5jcwg/KACIQCro+fG
      Yzus9IOyjd3w9GWF8lKDmM/ArQ6NU0XXEgaeAg==
      -----END CERTIFICATE-----
    EOT
  }
}
