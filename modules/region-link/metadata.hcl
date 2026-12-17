# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

module {
  name        = "region-link"
  version     = "0.1.0"
  description = "Links services of independent Norca regions over mTLS through Envoy: a region exports a service to named peer regions, a peer imports it as a local service that its mesh clients reach through their sidecars. The peers trust each other's public CA bundles, given as values; no trust root, token or secret is shared between the regions. One release per region."

  requires {
    norca = ">= 0.3.0"
  }
}

ui {
  tab "general" {
    label = "General"
    icon  = "settings"
  }
  tab "links" {
    label = "Links"
    icon  = "network"
  }
  tab "envoy" {
    label = "Envoy"
    icon  = "cpu"
  }
}
