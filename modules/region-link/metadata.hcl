# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

module {
  name        = "region-link"
  version     = "0.2.0"
  description = "Links services of independent Norca regions over mTLS through Envoy: a region exports a service to named peer regions, a peer imports it as a local service that its mesh clients reach through their sidecars. The link gateways present link certificates of the region link CA, which every linked region trusts; no key or secret moves between the regions. The link table is in Variables that Envoy applies while running, so a link change replaces no allocation. One release per region."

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
