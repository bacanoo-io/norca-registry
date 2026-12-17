# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# Envoy installed on the nodes instead of an image: the exec driver runs
# envoy_binary in the network namespace of each group. Region eu, importing
# us's db (see two-regions-eu.vars.hcl for the whole link).
envoy_driver    = "exec"
envoy_binary    = "/usr/local/bin/envoy"
envoy_log_level = "warning"
envoy_resources = { cpu = 300, memory = 192 }

imports = [
  { peer = "us", service = "db", local_name = "postgres-us", addresses = ["gw1.us.example.net:8443"] },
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
