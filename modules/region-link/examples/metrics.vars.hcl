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
