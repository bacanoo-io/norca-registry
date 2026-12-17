# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The values of a link and what the module derives from them. The tests read
# the derived values through the outputs: an assertion reads var, rigger,
# resource and output, not local. The CA bundles are placeholders, not
# certificates.

test "an export names an unknown peer is refused" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["eu"] }]
  }

  expect_error = "exports[].peers names a region which is not in peers"
}

test "an import names an unknown peer is refused" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "eu", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "imports[].peer names a region which is not in peers"
}

test "two imports with one local name are refused" {
  values = {
    peers = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "us", service = "cache", local_name = "us-db", addresses = ["192.0.2.10:8443"] },
    ]
  }

  expect_error = "two imports have the same local_name"
}

test "a name that is not a SPIFFE segment is refused" {
  values = {
    peers = { "us east" = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
  }

  expect_error = "var.peers has the key \"us east\", which does not match ^[A-Za-z0-9._-]+$"
}

test "a peer without a CA bundle is refused" {
  values = {
    peers = { us = { ca_bundle = "" } }
  }

  expect_error = "var.peers[\"us\"].ca_bundle has 0 characters, fewer than 1"
}

test "a CA bundle without a certificate is refused" {
  values = {
    peers = { us = { ca_bundle = "us-ca.pem" } }
  }

  expect_error = "a ca_bundle of peers holds no PEM certificate"
}

test "the own region is not a peer" {
  region = "eu"

  values = {
    peers = { EU = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
  }

  expect_error = "peers names the own region"
}

test "an own region name that is not a SPIFFE segment is refused" {
  region = "eu west"

  expect_error = "the name of this region is not a region name"
}

test "an import without an address is refused" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "us", service = "db", addresses = [] }]
  }

  expect_error = "var.imports[0].addresses has 0 items, fewer than 1"
}

test "a link port among the local ports is refused" {
  values = {
    port = 21001
  }

  expect_error = "port is one of the local ports"
}

test "local_name defaults to <peer>-<service>" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = output.import_routes[0].local_name == "us-db"
    error_message = "an import without local_name is the local service <peer>-<service>"
  }
}

test "trust domain defaults to the region name" {
  values = {
    peers = {
      US_East = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap      = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n", trust_domain = "asia.example" }
    }
  }

  # Norca's default trust domain of a region (defaultMTLSTrustDomain): the
  # name lower case, a character outside [a-z0-9._-] as -, then .norca.
  assert {
    condition     = output.peer_trust_domain["US_East"] == "us_east.norca"
    error_message = "the trust domain of a peer is Norca's default of its region name"
  }

  assert {
    condition     = output.peer_trust_domain["ap"] == "asia.example"
    error_message = "a trust domain given for a peer is used as it is"
  }
}

test "the identities of a peer" {
  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap = {
        ca_bundle      = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n"
        namespace      = "links"
        job            = "link"
        inbound_group  = "in"
        outbound_group = "out"
      }
    }
  }

  assert {
    condition     = output.peer_spiffe_outbound["us"] == "spiffe://us.norca/ns/default/job/region-link/group/outbound"
    error_message = "a peer's link client is the outbound group of its region-link job in default"
  }

  assert {
    condition     = output.peer_spiffe_inbound["us"] == "spiffe://us.norca/ns/default/job/region-link/group/inbound"
    error_message = "a peer's link gateway is the inbound group of its region-link job in default"
  }

  assert {
    condition = (
      output.peer_spiffe_outbound["ap"] == "spiffe://ap.norca/ns/links/job/link/group/out" &&
      output.peer_spiffe_inbound["ap"] == "spiffe://ap.norca/ns/links/job/link/group/in"
    )
    error_message = "the namespace, job and groups of a peer are its own"
  }
}

test "sni names export, caller and receiver" {
  region = "eu"

  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
    }
    exports = [
      { name = "db", service = "postgres", peers = ["us", "ap"] },
      { name = "cache", service = "redis", peers = ["us"] },
    ]
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443", "192.0.2.11:8443"] },
      { peer = "ap", service = "kv", local_name = "kv-asia", addresses = ["gw.ap.example:8443"] },
    ]
  }

  assert {
    condition     = output.export_chains[0].sni == "db.us.eu.link" && output.export_chains[0].export == "db" && output.export_chains[0].peer == "us"
    error_message = "the export db for the peer us has the SNI db.us.eu.link"
  }

  assert {
    condition     = output.import_routes[0].sni == "db.eu.us.link"
    error_message = "the import of db from us has the SNI db.eu.us.link"
  }

  assert {
    condition     = [for c in output.export_chains : c.sni] == ["db.us.eu.link", "db.ap.eu.link", "cache.us.eu.link"]
    error_message = "one chain per export and peer"
  }

  assert {
    condition = (
      [for c in output.export_chains : c.ca_file] == ["local/peers/us.pem", "local/peers/ap.pem", "local/peers/us.pem"] &&
      [for r in output.import_routes : r.ca_file] == ["local/peers/us.pem", "local/peers/ap.pem"]
    )
    error_message = "a chain and a route trust the CA file of their peer"
  }

  assert {
    condition     = output.import_routes[1].local_name == "kv-asia" && output.import_routes[1].addresses == ["gw.ap.example:8443"]
    error_message = "an import keeps its local_name and addresses"
  }
}

test "the local ports" {
  values = {
    peers = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [
      { name = "db", service = "postgres", peers = ["us"] },
      { name = "cache", service = "redis", peers = ["us"] },
    ]
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "us", service = "kv", addresses = ["192.0.2.10:8443"] },
    ]
  }

  assert {
    condition     = [for c in output.export_chains : c.upstream_port] == [21001, 21002]
    error_message = "the exports get local_port_base + 1 + their index"
  }

  assert {
    condition     = [for r in output.import_routes : r.port] == [21100, 21101]
    error_message = "the imports get local_port_base + 100 + their index"
  }
}

test "another local port base" {
  values = {
    local_port_base = 30000
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = output.export_chains[0].upstream_port == 30001 && output.import_routes[0].port == 30100
    error_message = "the local ports follow local_port_base"
  }
}

test "no links by default" {
  assert {
    condition     = length(output.export_chains) == 0 && length(output.import_routes) == 0 && length(output.peer_trust_domain) == 0
    error_message = "without values the module links nothing"
  }
}
