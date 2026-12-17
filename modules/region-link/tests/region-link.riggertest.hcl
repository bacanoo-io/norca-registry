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

  expect_error = "two imports have the same local_name (an empty local_name is <lower-case peer>-<service>)"
}

test "a name that is not a SPIFFE segment is refused" {
  values = {
    peers = { "us east" = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
  }

  expect_error = "var.peers has the key \"us east\", which does not match ^[A-Za-z0-9._-]{1,63}$"
}

test "a region name of 64 characters is refused" {
  values = {
    peers = { "${join("", [for n in range(64) : "a"])}" = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
  }

  expect_error = "which does not match ^[A-Za-z0-9._-]{1,63}$"
}

test "an own region name of 64 characters is refused" {
  region = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "the name of this region is not a region name"
}

test "a region name of dots only is refused" {
  values = {
    peers = { "." = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
  }

  expect_error = "a key of peers is made of dots only"
}

test "an own region name of dots only is refused" {
  region = ".."

  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "the name of this region is not a region name"
}

test "peers that differ in case only are refused" {
  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      US = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
    }
  }

  expect_error = "two keys of peers differ in case only"
}

test "a job named . is refused" {
  values = {
    peers = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n", job = "." } }
  }

  expect_error = "var.peers[\"us\"].job is \".\", which does not match"
}

test "a group named .. is refused" {
  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n", inbound_group = ".." }
      ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n", outbound_group = ".." }
    }
  }

  expect_error = "var.peers[\"us\"].inbound_group is \"..\", which does not match"
}

test "an outbound group named .. is refused" {
  values = {
    peers = { ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n", outbound_group = ".." } }
  }

  expect_error = "var.peers[\"ap\"].outbound_group is \"..\", which does not match"
}

test "a trust domain named . is refused" {
  values = {
    peers = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n", trust_domain = "." } }
  }

  expect_error = "var.peers[\"us\"].trust_domain is \".\", which does not match"
}

test "a trust domain named .. is refused" {
  values = {
    peers = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n", trust_domain = ".." } }
  }

  expect_error = "var.peers[\"us\"].trust_domain is \"..\", which does not match"
}

test "segments with dots that are not . or .." {
  values = {
    peers = {
      us = {
        ca_bundle      = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n"
        job            = "..."
        inbound_group  = ".in"
        outbound_group = "out.v2"
      }
    }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition     = output.peer_spiffe_inbound["us"] == "spiffe://us.norca/ns/default/job/.../group/.in"
    error_message = "a segment of dots and other characters is a SPIFFE segment"
  }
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
    peers   = { EU = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["EU"] }]
  }

  expect_error = "peers names the own region"
}

test "an own region name that is not a SPIFFE segment is refused" {
  region = "eu west"

  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "the name of this region is not a region name"
}

test "an import without an address is refused" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "us", service = "db", addresses = [] }]
  }

  expect_error = "var.imports[0].addresses has 0 items, fewer than 1"
}

test "an address with port 0 is refused" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:0"] }]
  }

  expect_error = "var.imports[0].addresses[0] is \"192.0.2.10:0\", which does not match"
}

test "an address with port 99999 is refused" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "us", service = "db", addresses = ["gw.us.example:99999"] }]
  }

  expect_error = "var.imports[0].addresses[0] is \"gw.us.example:99999\", which does not match"
}

test "addresses with ports 1 to 65535" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:1", "gw.us.example:65535"] }]
  }

  assert {
    condition     = length(output.import_routes[0].addresses) == 2
    error_message = "ports 1 and 65535 are addresses"
  }
}

test "an IPv6 address is refused" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443", "[2001:db8::1]:8443"] }]
  }

  expect_error = "an address of an import is an IPv6 address: the link Envoys run in the IPv4-only bridge network of their group"
}

test "a default local name that is not a service name is refused" {
  values = {
    peers   = { us_east = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "us_east", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "the local_name of an import (<lower-case peer>-<service> when empty) is not a service name"
}

test "a local name that is a service of the module is refused" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "us", service = "db", local_name = "region-link-out", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "service_name, inbound_mesh_service, outbound_service, the metrics services (<service_name>-metrics and <outbound_service>-metrics with metrics_enabled) and the local names of the imports are different services"
}

test "two services of the module with one name are refused" {
  values = {
    inbound_mesh_service = "region-link"
    peers                = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports              = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "service_name, inbound_mesh_service, outbound_service, the metrics services (<service_name>-metrics and <outbound_service>-metrics with metrics_enabled) and the local names of the imports are different services"
}

test "89 exports fit" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [for n in range(89) : { name = "e${n}", service = "s${n}", peers = ["us"] }]
  }

  assert {
    condition     = output.export_chains[88].upstream_port == 19089
    error_message = "the last export port is local_port_base + 89"
  }
}

test "90 exports are refused" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [for n in range(90) : { name = "e${n}", service = "s${n}", peers = ["us"] }]
  }

  expect_error = "at most 89 exports"
}

test "import ports past 65535 are refused" {
  values = {
    local_port_base = 65000
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports         = [for n in range(437) : { peer = "us", service = "s${n}", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "the local ports of the imports (local_port_base + 100 + their index) go past 65535"
}

test "import ports up to 65535 fit" {
  values = {
    local_port_base = 65000
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports         = [for n in range(436) : { peer = "us", service = "s${n}", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = output.import_routes[435].port == 65535
    error_message = "the last import port is 65535"
  }
}

test "too little CPU for Envoy is refused" {
  values = {
    envoy_resources = { cpu = 10, memory = 128 }
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "envoy_resources: cpu is a whole number of at least 20"
}

test "exec without an Envoy binary is refused" {
  values = {
    envoy_driver = "exec"
    peers        = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports      = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "envoy_driver = \"exec\" needs envoy_binary"
}

test "a link port among the local ports is refused" {
  values = {
    port    = 19001
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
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

test "the default local_name has the peer in lower case" {
  values = {
    peers   = { US = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "US", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = output.import_routes[0].local_name == "us-db" && output.import_routes[0].sni == "db.global.us.link"
    error_message = "the default local_name writes the peer in lower case, as the SNI does"
  }
}

test "trust domain defaults to the region name" {
  values = {
    peers = {
      US_East = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap      = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n", trust_domain = "asia.example" }
    }
    exports = [{ name = "db", service = "postgres", peers = ["US_East", "ap"] }]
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
    exports = [{ name = "db", service = "postgres", peers = ["us", "ap"] }]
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
    condition     = [for c in output.export_chains : c.upstream_port] == [19001, 19002]
    error_message = "the exports get local_port_base + 1 + their index"
  }

  assert {
    condition     = [for r in output.import_routes : r.port] == [19100, 19101]
    error_message = "the imports get local_port_base + 100 + their index"
  }
}

test "another local port base" {
  values = {
    local_port_base = 40000
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = output.export_chains[0].upstream_port == 40001 && output.import_routes[0].port == 40100
    error_message = "the local ports follow local_port_base"
  }
}

# Without values the module links nothing: the job would have no group, which
# Norca refuses at install. Every link names a peer, so peers has no default.
test "a release without peers is refused" {
  expect_error = "The variable \"peers\" has no default"
}

test "peers without links are refused" {
  values = {
    peers = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
  }

  expect_error = "exports and imports are both empty"
}

test "one import is a release" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = keys(resource.job["region-link"].group) == ["outbound"]
    error_message = "a release with one import has the outbound group only"
  }
}

# The local ports and the injected sidecar: the sidecar of a mesh service
# listens in the group's network namespace on its dynamic port (20000-32000
# by default, the same number inside), so the local ports stay out of that
# range.

test "the local ports are below the dynamic port range by default" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [for n in range(89) : { name = "e${n}", service = "s${n}", peers = ["us"] }]
    imports = [for n in range(3) : { peer = "us", service = "s${n}", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.service[1].port == "19000" &&
      alltrue([for c in output.export_chains : c.upstream_port >= 19001 && c.upstream_port < 20000]) &&
      resource.job["region-link"].group.outbound.service[0].port == "19090" &&
      alltrue([for r in output.import_routes : r.port < 20000])
    )
    error_message = "the local ports start at 19000 and end below 20000"
  }
}

test "local ports in the dynamic port range are refused" {
  values = {
    local_port_base = 21000
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "the local ports (local_port_base to local_port_base + 99 + the number of imports) overlap 20000-32000"
}

test "local ports that reach into the dynamic port range are refused" {
  values = {
    local_port_base = 19850
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports         = [for n in range(51) : { peer = "us", service = "s${n}", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "overlap 20000-32000"
}

test "local ports up to the dynamic port range fit" {
  values = {
    local_port_base = 19850
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports         = [for n in range(50) : { peer = "us", service = "s${n}", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = output.import_routes[49].port == 19999
    error_message = "the last import port is 19999"
  }
}

test "local ports above the dynamic port range fit" {
  values = {
    local_port_base = 32001
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.service[1].port == "32001" &&
      output.export_chains[0].upstream_port == 32002 &&
      resource.job["region-link"].group.outbound.service[0].port == "32091" &&
      output.import_routes[0].port == 32101
    )
    error_message = "with local_port_base 32001 the local ports are 32001, 32002, 32091 and 32101"
  }
}

# The inbound group: the link Envoy and the way into the mesh. The Envoy
# files hold runtime values (the task's directories), which jsondecode
# refuses; the tests read the configuration through the outputs and check
# that the templates write it as JSON.

test "no exports, no inbound group" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = []
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = !contains(keys(resource.job["region-link"].group), "inbound")
    error_message = "the job has no inbound group without exports"
  }
}

test "only the link port is published" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition     = resource.job["region-link"].group.inbound.network.mode == "bridge"
    error_message = "the inbound group has a bridge network"
  }

  assert {
    condition = (
      keys(resource.job["region-link"].group.inbound.network.port) == ["link"] &&
      resource.job["region-link"].group.inbound.network.port.link.static == 8443 &&
      resource.job["region-link"].group.inbound.network.port.link.to == 8443
    )
    error_message = "the link port is the only port, static on var.port and mapped to it"
  }

  assert {
    condition     = [for k, p in resource.job["region-link"].group.inbound.network.port : k if try(p.static, null) != null] == ["link"]
    error_message = "no other port is static"
  }

  assert {
    condition     = resource.job["region-link"].group.inbound.network.port.link.host_network == null
    error_message = "no host network without host_network"
  }
}

test "the link port on a host network" {
  values = {
    port         = 9443
    host_network = "public"
    peers        = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports      = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.network.port.link.static == 9443 &&
      resource.job["region-link"].group.inbound.network.port.link.to == 9443 &&
      resource.job["region-link"].group.inbound.network.port.link.host_network == "public"
    )
    error_message = "the link port is var.port on var.host_network"
  }
}

test "the link listener has an app mode service" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.service[0].name == "region-link" &&
      resource.job["region-link"].group.inbound.service[0].port == "link" &&
      resource.job["region-link"].group.inbound.service[0].mtls.mode == "app"
    )
    error_message = "the service region-link is on the link port in mtls mode app"
  }
}

test "exports reach local services through the mesh" {
  namespace = "links"

  values = {
    peers = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [
      { name = "db", service = "postgres", peers = ["us"] },
      { name = "cache", service = "redis", namespace = "kv", peers = ["us"] },
    ]
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.service[1].name == "region-link-in" &&
      resource.job["region-link"].group.inbound.service[1].port == "19000" &&
      resource.job["region-link"].group.inbound.service[1].mtls.mode == "sidecar"
    )
    error_message = "the service region-link-in is in mtls mode sidecar on the numeric port local_port_base"
  }

  assert {
    condition = resource.job["region-link"].group.inbound.service[1].mtls.upstream == {
      export-db    = { service = "postgres", namespace = "links", local_port = 19001 }
      export-cache = { service = "redis", namespace = "kv", local_port = 19002 }
    }
    error_message = "one upstream per export, in the export's namespace or the release's, on the export's local port"
  }

  assert {
    condition     = !contains(keys(resource.job["region-link"]), "namespace")
    error_message = "the job runs in the namespace of the release"
  }
}

test "the link task" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.task.link.kind == "region-link:inbound" &&
      resource.job["region-link"].group.inbound.task.link.driver == "docker" &&
      resource.job["region-link"].group.inbound.task.link.shutdown_delay == "5s"
    )
    error_message = "the task link is of kind region-link:inbound, with docker and a shutdown delay"
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.task.link.config.image == runtime("meta.norca.mtls.envoy_image") &&
      resource.job["region-link"].group.inbound.task.link.config.command == null
    )
    error_message = "without envoy_image the image is the one of the node meta"
  }

  assert {
    condition = resource.job["region-link"].group.inbound.task.link.config.args == [
      "-c", "${runtime_env("NORCA_TASK_DIR")}/envoy/inbound.json", "-l", runtime("meta.norca.mtls.envoy_log_level"), "--disable-hot-restart",
    ]
    error_message = "Envoy reads local/envoy/inbound.json, at the log level of the node meta"
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.task.link.constraint.attribute == runtime("attr.norca.version") &&
      resource.job["region-link"].group.inbound.task.link.constraint.operator == "is_set"
    )
    error_message = "the task runs on Norca clients only"
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.count == 1 &&
      [for c in resource.job["region-link"].group.inbound.constraint : c.operator] == ["distinct_hosts"]
    )
    error_message = "one instance, on distinct hosts"
  }
}

test "the link task with an image and a log level" {
  values = {
    envoy_image     = "docker.io/envoyproxy/envoy:v1.40.1"
    envoy_log_level = "debug"
    inbound_count   = 1
    distinct_hosts  = false
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.task.link.config.image == "docker.io/envoyproxy/envoy:v1.40.1" &&
      resource.job["region-link"].group.inbound.task.link.config.args[3] == "debug"
    )
    error_message = "envoy_image and envoy_log_level win over the node meta"
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.count == 1 &&
      length(resource.job["region-link"].group.inbound.constraint) == 0
    )
    error_message = "inbound_count instances, distinct_hosts off"
  }
}

test "more inbound instances without distinct_hosts are refused" {
  values = {
    inbound_count  = 2
    distinct_hosts = false
    peers          = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports        = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "distinct_hosts = false with more than one instance of a group that has a static port"
}

test "more outbound instances with a static metrics port without distinct_hosts are refused" {
  values = {
    outbound_count  = 2
    distinct_hosts  = false
    metrics_enabled = true
    metrics_port    = 9100
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "distinct_hosts = false with more than one instance of a group that has a static port"
}

test "an inbound_count without exports does not need distinct_hosts" {
  values = {
    inbound_count  = 2
    outbound_count = 2
    distinct_hosts = false
    peers          = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports        = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = resource.job["region-link"].group.outbound.count == 2
    error_message = "the outbound group has no static port: more instances without distinct_hosts"
  }
}

test "the link task with an Envoy binary" {
  values = {
    envoy_driver = "exec"
    envoy_binary = "/usr/local/bin/envoy"
    peers        = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports      = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.task.link.driver == "exec" &&
      resource.job["region-link"].group.inbound.task.link.config.command == "/usr/local/bin/envoy" &&
      resource.job["region-link"].group.inbound.task.link.config.image == null
    )
    error_message = "exec runs envoy_binary"
  }
}

test "one chain per export and peer" {
  region = "eu"

  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIC\n-----END CERTIFICATE-----\n", namespace = "links", job = "rl" }
    }
    exports = [
      { name = "db", service = "postgres", peers = ["us", "ap"] },
      { name = "cache", service = "redis", peers = ["us"] },
    ]
  }

  assert {
    condition = [
      for fc in output.inbound_envoy_config.static_resources.listeners[0].filter_chains :
      fc.filter_chain_match.server_names
    ] == [["db.us.eu.link"], ["db.ap.eu.link"], ["cache.us.eu.link"]]
    error_message = "three chains, by SNI <export>.<peer>.<own region>.link"
  }

  assert {
    condition = [
      for fc in output.inbound_envoy_config.static_resources.listeners[0].filter_chains :
      fc.transport_socket.typed_config.common_tls_context.combined_validation_context.validation_context_sds_secret_config
      ] == [
      { name = "peer-ca-us", sds_config = { path_config_source = { path = "${runtime_env("NORCA_TASK_DIR")}/envoy/peer-ca-us.json", watched_directory = { path = "${runtime_env("NORCA_TASK_DIR")}/peers" } }, resource_api_version = "V3" } },
      { name = "peer-ca-ap", sds_config = { path_config_source = { path = "${runtime_env("NORCA_TASK_DIR")}/envoy/peer-ca-ap.json", watched_directory = { path = "${runtime_env("NORCA_TASK_DIR")}/peers" } }, resource_api_version = "V3" } },
      { name = "peer-ca-us", sds_config = { path_config_source = { path = "${runtime_env("NORCA_TASK_DIR")}/envoy/peer-ca-us.json", watched_directory = { path = "${runtime_env("NORCA_TASK_DIR")}/peers" } }, resource_api_version = "V3" } },
    ]
    error_message = "each chain trusts its peer's CA bundle only, through the peer's SDS file"
  }

  assert {
    condition = [
      for fc in output.inbound_envoy_config.static_resources.listeners[0].filter_chains :
      fc.transport_socket.typed_config.common_tls_context.combined_validation_context.default_validation_context
      ] == [
      { match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = "spiffe://us.norca/ns/default/job/region-link/group/outbound" } }] },
      { match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = "spiffe://ap.norca/ns/links/job/rl/group/outbound" } }] },
      { match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = "spiffe://us.norca/ns/default/job/region-link/group/outbound" } }] },
    ]
    error_message = "each chain admits exactly the SPIFFE ID of its peer's outbound group, static in the configuration"
  }

  assert {
    condition = [
      for fc in output.inbound_envoy_config.static_resources.listeners[0].filter_chains :
      [for f in fc.filters : [f.name, f.typed_config.cluster]]
    ] == [[["envoy.filters.network.tcp_proxy", "export_db"]], [["envoy.filters.network.tcp_proxy", "export_db"]], [["envoy.filters.network.tcp_proxy", "export_cache"]]]
    error_message = "each chain is a TCP proxy to the cluster of its export"
  }

  assert {
    condition = {
      for c in output.inbound_envoy_config.static_resources.clusters :
      c.name => [for e in c.load_assignment.endpoints[0].lb_endpoints : e.endpoint.address.socket_address]
      } == {
      export_db    = [{ address = "127.0.0.1", port_value = 19001 }]
      export_cache = [{ address = "127.0.0.1", port_value = 19002 }]
    }
    error_message = "the cluster of an export is its local port on 127.0.0.1"
  }

  assert {
    condition = (
      output.inbound_envoy_config.static_resources.listeners[0].address.socket_address == { address = "0.0.0.0", port_value = 8443 } &&
      !contains(keys(output.inbound_envoy_config.static_resources.listeners[0]), "default_filter_chain")
    )
    error_message = "one listener on the link port, and no chain for a name no export has"
  }
}

test "the Envoy files are the configuration as JSON" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition = (
      [for t in resource.job["region-link"].group.inbound.task.link.template : t.data if t.destination == "local/envoy/inbound.json"] == [jsonencode(output.inbound_envoy_config)] &&
      [for t in resource.job["region-link"].group.inbound.task.link.template : t.data if t.destination == "local/envoy/sds-cert.json"] == [jsonencode(output.envoy_cert_secret)]
    )
    error_message = "the task writes local/envoy/inbound.json and local/envoy/sds-cert.json from the configuration the tests read"
  }
}

test "client certificates are required" {
  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIC\n-----END CERTIFICATE-----\n" }
    }
    exports = [
      { name = "db", service = "postgres", peers = ["us", "ap"] },
      { name = "cache", service = "redis", peers = ["us"] },
    ]
  }

  assert {
    condition = [
      for fc in output.inbound_envoy_config.static_resources.listeners[0].filter_chains :
      fc.transport_socket.typed_config.require_client_certificate
    ] == [true, true, true]
    error_message = "every chain requires a client certificate"
  }
}

test "certificates through file SDS with a watched directory" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition = output.envoy_cert_secret.resources == [{
      "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.Secret"
      name    = "workload"
      tls_certificate = {
        certificate_chain = { filename = "${runtime_env("NORCA_SECRETS_DIR")}/mtls/cert.pem" }
        private_key       = { filename = "${runtime_env("NORCA_SECRETS_DIR")}/mtls/key.pem" }
        watched_directory = { path = "${runtime_env("NORCA_SECRETS_DIR")}/mtls" }
      }
    }]
    error_message = "the secret names the certificate and the key of the mtls hook and watches their directory"
  }

  assert {
    condition = [
      for fc in output.inbound_envoy_config.static_resources.listeners[0].filter_chains :
      fc.transport_socket.typed_config.common_tls_context.tls_certificate_sds_secret_configs
      ] == [[{
        name       = "workload"
        sds_config = { path_config_source = { path = "${runtime_env("NORCA_TASK_DIR")}/envoy/sds-cert.json" }, resource_api_version = "V3" }
    }]]
    error_message = "the chains take the certificate from the SDS file"
  }

  assert {
    condition = output.inbound_envoy_config.node == {
      id      = "${runtime_env("NORCA_ALLOC_ID")}-${runtime_env("NORCA_TASK_NAME")}"
      cluster = "region-link"
    }
    error_message = "SDS from a file needs the node id and cluster of Envoy"
  }
}

test "each peer CA is its own file" {
  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIC\n-----END CERTIFICATE-----\n" }
      jp = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIID\n-----END CERTIFICATE-----\n" }
    }
    exports = [
      { name = "db", service = "postgres", peers = ["us", "ap"] },
      { name = "cache", service = "redis", peers = ["us"] },
    ]
  }

  assert {
    condition = {
      for t in resource.job["region-link"].group.inbound.task.link.template : t.destination => [t.data, t.change_mode] if can(regex("^local/peers/", t.destination))
      } == {
      "local/peers/us.pem" = ["{{ with nomadVar \"nomad/jobs/region-link\" }}{{ (index . \"us\").Value }}{{ end }}", "noop"]
      "local/peers/ap.pem" = ["{{ with nomadVar \"nomad/jobs/region-link\" }}{{ (index . \"ap\").Value }}{{ end }}", "noop"]
    }
    error_message = "one file per peer an export names, its item of the Variable, written without a restart"
  }
}

# The outbound group: each import is a local sidecar service, whose sidecar
# hands the mesh clients' streams to the outbound link Envoy on the import's
# local port; the Envoy carries them over mTLS to the peer's link gateways.

test "no imports, no outbound group" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports = []
  }

  assert {
    condition     = keys(resource.job["region-link"].group) == ["inbound"]
    error_message = "the job has no outbound group without imports"
  }
}

test "two imports of one service of one peer are refused" {
  values = {
    peers = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "us", service = "db", local_name = "us-db-2", addresses = ["192.0.2.11:8443"] },
    ]
  }

  expect_error = "two imports name one service of one peer"
}

test "no host port for imports" {
  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIC\n-----END CERTIFICATE-----\n" }
    }
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "ap", service = "kv", local_name = "kv-asia", addresses = ["gw.ap.example:8443"] },
    ]
  }

  assert {
    condition     = resource.job["region-link"].group.outbound.network.mode == "bridge"
    error_message = "the outbound group has a bridge network"
  }

  assert {
    condition     = resource.job["region-link"].group.outbound.network.port == {}
    error_message = "the outbound group has no port: nothing of it is published on the node"
  }

  assert {
    condition = {
      for s in resource.job["region-link"].group.outbound.service : s.name => s.port if s.mtls.mode == "sidecar"
    } == { for r in output.import_routes : r.local_name => tostring(r.port) }
    error_message = "the port of each import service is its local port as a number"
  }

  assert {
    condition = {
      for s in resource.job["region-link"].group.outbound.service : s.name => s.port if s.mtls.mode == "sidecar"
    } == { us-db = "19100", kv-asia = "19101" }
    error_message = "the imports are on local_port_base + 100 + their index"
  }
}

test "an import is a sidecar service" {
  namespace = "links"

  values = {
    peers = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "us", service = "cache", local_name = "cache-us", addresses = ["192.0.2.10:8443"] },
    ]
  }

  assert {
    condition = [
      for s in resource.job["region-link"].group.outbound.service : [s.name, s.port, s.provider, s.mtls.mode]
      ] == [
      ["region-link-out", "19090", "nomad", "app"],
      ["us-db", "19100", "nomad", "sidecar"],
      ["cache-us", "19101", "nomad", "sidecar"],
    ]
    error_message = "the app mode service outbound_service on local_port_base + 90, then one sidecar service per import, by its local name"
  }

  assert {
    condition     = [for s in resource.job["region-link"].group.outbound.service : s.mtls.upstream] == [{}, {}, {}]
    error_message = "the services of the outbound group have no upstreams"
  }
}

test "an import goes to the peer gateway" {
  region = "eu"

  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIC\n-----END CERTIFICATE-----\n", namespace = "links", job = "rl", inbound_group = "in" }
    }
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443", "gw2.us.example:9443"] },
      { peer = "ap", service = "kv", local_name = "kv-asia", addresses = ["198.51.100.7:8443"] },
    ]
  }

  assert {
    condition = [
      for l in output.outbound_envoy_config.static_resources.listeners : [
        l.address.socket_address,
        [for fc in l.filter_chains : [for f in fc.filters : [f.name, f.typed_config.cluster]]],
      ]
      ] == [
      [{ address = "127.0.0.1", port_value = 19100 }, [[["envoy.filters.network.tcp_proxy", "import_us_db"]]]],
      [{ address = "127.0.0.1", port_value = 19101 }, [[["envoy.filters.network.tcp_proxy", "import_ap_kv"]]]],
    ]
    error_message = "one listener per import on 127.0.0.1 and its local port, a TCP proxy to the cluster import_<peer>_<service>"
  }

  assert {
    condition     = [for c in output.outbound_envoy_config.static_resources.clusters : [c.name, c.type]] == [["import_us_db", "STRICT_DNS"], ["import_ap_kv", "STRICT_DNS"]]
    error_message = "one STRICT_DNS cluster per import"
  }

  assert {
    condition     = alltrue([for c in output.outbound_envoy_config.static_resources.clusters : c.dns_lookup_family == "V4_ONLY"])
    error_message = "the bridge network is IPv4 only: a DNS name of a gateway resolves to its A records"
  }

  assert {
    condition = {
      for c in output.outbound_envoy_config.static_resources.clusters :
      c.name => [for e in c.load_assignment.endpoints[0].lb_endpoints : e.endpoint.address.socket_address]
      } == {
      import_us_db = [{ address = "192.0.2.10", port_value = 8443 }, { address = "gw2.us.example", port_value = 9443 }]
      import_ap_kv = [{ address = "198.51.100.7", port_value = 8443 }]
    }
    error_message = "the cluster of an import has every address of the import"
  }

  assert {
    condition = alltrue([
      for c in output.outbound_envoy_config.static_resources.clusters :
      length(c.health_checks) == 1 && c.health_checks[0].tcp_health_check == {}
    ])
    error_message = "each cluster checks its gateways with a TCP health check"
  }

  # A TLS check would pass the gateway's chain and open a connection to the
  # exported service at each check.
  assert {
    condition = alltrue([
      for c in output.outbound_envoy_config.static_resources.clusters :
      c.health_checks[0].transport_socket_match_criteria == { health_check = "tcp" } &&
      c.transport_socket_matches == [{
        name             = "health_check"
        match            = { health_check = "tcp" }
        transport_socket = { name = "envoy.transport_sockets.raw_buffer", typed_config = { "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.raw_buffer.v3.RawBuffer" } }
      }]
    ])
    error_message = "the health check connects without TLS"
  }

  assert {
    condition = alltrue(flatten([
      for c in output.outbound_envoy_config.static_resources.clusters :
      [for e in c.load_assignment.endpoints[0].lb_endpoints : !contains(keys(e), "metadata")]
    ]))
    error_message = "no endpoint selects the plain socket: the links take the TLS socket of the cluster"
  }

  assert {
    condition = [
      for c in output.outbound_envoy_config.static_resources.clusters :
      [c.transport_socket.name, c.transport_socket.typed_config["@type"], c.transport_socket.typed_config.sni]
      ] == [
      ["envoy.transport_sockets.tls", "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.UpstreamTlsContext", "db.eu.us.link"],
      ["envoy.transport_sockets.tls", "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.UpstreamTlsContext", "kv.eu.ap.link"],
    ]
    error_message = "the link to an import is TLS with the SNI <service>.<own region>.<peer>.link"
  }

  assert {
    condition = [
      for c in output.outbound_envoy_config.static_resources.clusters :
      c.transport_socket.typed_config.common_tls_context.tls_certificate_sds_secret_configs
      ] == [for i in range(2) : [{
        name       = "workload"
        sds_config = { path_config_source = { path = "${runtime_env("NORCA_TASK_DIR")}/envoy/sds-cert.json" }, resource_api_version = "V3" }
    }]]
    error_message = "the client certificate comes from the SDS file"
  }

  assert {
    condition = [
      for c in output.outbound_envoy_config.static_resources.clusters :
      c.transport_socket.typed_config.common_tls_context.combined_validation_context.validation_context_sds_secret_config.name
    ] == ["peer-ca-us", "peer-ca-ap"]
    error_message = "each import trusts its peer's CA bundle only, through the peer's SDS secret"
  }

  assert {
    condition = [
      for c in output.outbound_envoy_config.static_resources.clusters :
      c.transport_socket.typed_config.common_tls_context.combined_validation_context.default_validation_context
      ] == [
      { match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = "spiffe://us.norca/ns/default/job/region-link/group/inbound" } }] },
      { match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = "spiffe://ap.norca/ns/links/job/rl/group/in" } }] },
    ]
    error_message = "each import admits exactly the SPIFFE ID of its peer's inbound group"
  }
}

test "the outbound task" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.outbound.task.link.kind == "region-link:outbound" &&
      resource.job["region-link"].group.outbound.task.link.driver == "docker" &&
      resource.job["region-link"].group.outbound.task.link.shutdown_delay == "5s"
    )
    error_message = "the task link is of kind region-link:outbound, with docker and a shutdown delay"
  }

  assert {
    condition = (
      resource.job["region-link"].group.outbound.task.link.config.image == runtime("meta.norca.mtls.envoy_image") &&
      resource.job["region-link"].group.outbound.task.link.config.command == null
    )
    error_message = "without envoy_image the image is the one of the node meta"
  }

  assert {
    condition = resource.job["region-link"].group.outbound.task.link.config.args == [
      "-c", "${runtime_env("NORCA_TASK_DIR")}/envoy/outbound.json", "-l", runtime("meta.norca.mtls.envoy_log_level"), "--disable-hot-restart",
    ]
    error_message = "Envoy reads local/envoy/outbound.json, at the log level of the node meta"
  }

  assert {
    condition = (
      resource.job["region-link"].group.outbound.task.link.constraint.attribute == runtime("attr.norca.version") &&
      resource.job["region-link"].group.outbound.task.link.constraint.operator == "is_set"
    )
    error_message = "the task runs on Norca clients only"
  }

  assert {
    condition = (
      resource.job["region-link"].group.outbound.count == 1 &&
      [for c in resource.job["region-link"].group.outbound.constraint : c.operator] == ["distinct_hosts"]
    )
    error_message = "one instance, on distinct hosts"
  }

  assert {
    condition = (
      resource.job["region-link"].group.outbound.task.link.resources.cpu == 200 &&
      resource.job["region-link"].group.outbound.task.link.resources.memory == 128
    )
    error_message = "the task has envoy_resources"
  }
}

test "the outbound task with an image, a log level and more instances" {
  values = {
    envoy_image     = "docker.io/envoyproxy/envoy:v1.40.1"
    envoy_log_level = "debug"
    outbound_count  = 3
    distinct_hosts  = false
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.outbound.task.link.config.image == "docker.io/envoyproxy/envoy:v1.40.1" &&
      resource.job["region-link"].group.outbound.task.link.config.args[3] == "debug"
    )
    error_message = "envoy_image and envoy_log_level win over the node meta"
  }

  assert {
    condition = (
      resource.job["region-link"].group.outbound.count == 3 &&
      length(resource.job["region-link"].group.outbound.constraint) == 0
    )
    error_message = "outbound_count instances, distinct_hosts off"
  }
}

test "the outbound task with an Envoy binary" {
  values = {
    envoy_driver = "exec"
    envoy_binary = "/usr/local/bin/envoy"
    peers        = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports      = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.outbound.task.link.driver == "exec" &&
      resource.job["region-link"].group.outbound.task.link.config.command == "/usr/local/bin/envoy" &&
      resource.job["region-link"].group.outbound.task.link.config.image == null
    )
    error_message = "exec runs envoy_binary"
  }
}

test "the outbound Envoy files are the configuration as JSON" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      [for t in resource.job["region-link"].group.outbound.task.link.template : t.data if t.destination == "local/envoy/outbound.json"] == [jsonencode(output.outbound_envoy_config)] &&
      [for t in resource.job["region-link"].group.outbound.task.link.template : t.data if t.destination == "local/envoy/sds-cert.json"] == [jsonencode(output.envoy_cert_secret)]
    )
    error_message = "the task writes local/envoy/outbound.json and local/envoy/sds-cert.json from the configuration the tests read"
  }

  assert {
    condition = output.outbound_envoy_config.node == {
      id      = "${runtime_env("NORCA_ALLOC_ID")}-${runtime_env("NORCA_TASK_NAME")}"
      cluster = "region-link-out"
    }
    error_message = "SDS from a file needs the node id and cluster of Envoy: the cluster is outbound_service"
  }

  assert {
    condition     = !contains(keys(output.outbound_envoy_config), "admin")
    error_message = "the outbound Envoy has no admin interface"
  }
}

test "each peer CA once, in the group that needs it" {
  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIC\n-----END CERTIFICATE-----\n" }
      jp = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIID\n-----END CERTIFICATE-----\n" }
      cn = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIE\n-----END CERTIFICATE-----\n" }
    }
    exports = [
      { name = "db", service = "postgres", peers = ["us", "ap"] },
      { name = "cache", service = "redis", peers = ["us"] },
    ]
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "us", service = "kv", addresses = ["192.0.2.10:8443"] },
      { peer = "jp", service = "db", addresses = ["192.0.2.20:8443"] },
    ]
  }

  assert {
    condition = [
      for t in resource.job["region-link"].group.inbound.task.link.template : [t.destination, t.data] if can(regex("^local/peers/", t.destination))
      ] == [
      ["local/peers/us.pem", "{{ with nomadVar \"nomad/jobs/region-link\" }}{{ (index . \"us\").Value }}{{ end }}"],
      ["local/peers/ap.pem", "{{ with nomadVar \"nomad/jobs/region-link\" }}{{ (index . \"ap\").Value }}{{ end }}"],
    ]
    error_message = "the inbound group writes the bundle of each peer an export names, once"
  }

  assert {
    condition = [
      for t in resource.job["region-link"].group.outbound.task.link.template : [t.destination, t.data] if can(regex("^local/peers/", t.destination))
      ] == [
      ["local/peers/us.pem", "{{ with nomadVar \"nomad/jobs/region-link\" }}{{ (index . \"us\").Value }}{{ end }}"],
      ["local/peers/jp.pem", "{{ with nomadVar \"nomad/jobs/region-link\" }}{{ (index . \"jp\").Value }}{{ end }}"],
    ]
    error_message = "the outbound group writes the bundle of each peer an import names, once"
  }
}

test "Envoy reads each peer CA where the task writes it" {
  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIC\n-----END CERTIFICATE-----\n" }
      jp = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIID\n-----END CERTIFICATE-----\n" }
    }
    exports = [{ name = "db", service = "postgres", peers = ["us", "ap"] }]
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "jp", service = "db", addresses = ["192.0.2.20:8443"] },
    ]
  }

  # NORCA_TASK_DIR is the local directory of the task: the SDS file a
  # chain or a cluster names is a template of its task, and the bundle that
  # SDS file names is a template of its task too.
  assert {
    condition = alltrue([
      for g, sds in {
        inbound  = [for fc in output.inbound_envoy_config.static_resources.listeners[0].filter_chains : fc.transport_socket.typed_config.common_tls_context.combined_validation_context.validation_context_sds_secret_config]
        outbound = [for c in output.outbound_envoy_config.static_resources.clusters : c.transport_socket.typed_config.common_tls_context.combined_validation_context.validation_context_sds_secret_config]
        } : alltrue([
          for c in sds : length([
            for t in resource.job["region-link"].group[g].task.link.template : t
            if "local/${trimprefix(c.sds_config.path_config_source.path, "${runtime_env("NORCA_TASK_DIR")}/")}" == t.destination && t.data == jsonencode(output.peer_ca_secrets[trimprefix(c.name, "peer-ca-")])
          ]) == 1
      ])
    ])
    error_message = "each SDS file a chain or a cluster names is written by its task, with the secret of its peer"
  }

  assert {
    condition = alltrue([
      for g, peers in { inbound = ["us", "ap"], outbound = ["us", "jp"] } : sort([
        for t in resource.job["region-link"].group[g].task.link.template : t.destination if can(regex("^local/peers/", t.destination))
        ]) == sort([
        for p in peers : "local/${trimprefix(output.peer_ca_secrets[p].resources[0].validation_context.trusted_ca.filename, "${runtime_env("NORCA_TASK_DIR")}/")}"
      ])
    ])
    error_message = "the SDS secret of each peer names the bundle file its group's task writes"
  }
}

# Both groups come from one group block: the task, its files and the
# metrics are the same code for both directions.

test "the groups differ only in their data" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = keys(resource.job["region-link"].group) == ["inbound", "outbound"]
    error_message = "the job has the groups inbound and outbound"
  }

  assert {
    condition = [
      for g in ["inbound", "outbound"] : [
        resource.job["region-link"].group[g].task.link.kind,
        resource.job["region-link"].group[g].task.link.config.args[1],
        [for t in resource.job["region-link"].group[g].task.link.template : t.destination],
      ]
      ] == [
      ["region-link:inbound", "${runtime_env("NORCA_TASK_DIR")}/envoy/inbound.json", ["local/envoy/inbound.json", "local/envoy/sds-cert.json", "local/envoy/peer-ca-us.json", "local/peers/us.pem"]],
      ["region-link:outbound", "${runtime_env("NORCA_TASK_DIR")}/envoy/outbound.json", ["local/envoy/outbound.json", "local/envoy/sds-cert.json", "local/envoy/peer-ca-us.json", "local/peers/us.pem"]],
    ]
    error_message = "the task of each group is of its direction's kind and reads its direction's configuration"
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.task.link.resources == resource.job["region-link"].group.outbound.task.link.resources &&
      resource.job["region-link"].group.inbound.task.link.logs == resource.job["region-link"].group.outbound.task.link.logs &&
      resource.job["region-link"].group.inbound.task.link.constraint == resource.job["region-link"].group.outbound.task.link.constraint &&
      resource.job["region-link"].group.inbound.task.link.shutdown_delay == resource.job["region-link"].group.outbound.task.link.shutdown_delay
    )
    error_message = "the two tasks share resources, logs, constraint and shutdown delay"
  }
}

# The links themselves.

test "a link goes only to a gateway that passes the check" {
  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIC\n-----END CERTIFICATE-----\n" }
    }
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443", "192.0.2.11:8443"] },
      { peer = "us", service = "kv", addresses = ["192.0.2.10:8443"] },
      { peer = "ap", service = "db", addresses = ["192.0.2.20:8443", "192.0.2.21:8443", "192.0.2.22:8443", "192.0.2.23:8443"] },
    ]
  }

  assert {
    condition = [
      for c in output.outbound_envoy_config.static_resources.clusters : c.common_lb_config
    ] == [for i in range(3) : { healthy_panic_threshold = { value = 0 } }]
    error_message = "no panic mode: with every gateway failing the check, no link goes to any of them"
  }

  assert {
    condition = [
      for l in output.outbound_envoy_config.static_resources.listeners : l.filter_chains[0].filters[0].typed_config.max_connect_attempts
    ] == [2, 1, 3]
    error_message = "a link tries each gateway of the import once, at most three"
  }
}

test "an idle link is closed after an hour on both sides" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }, { name = "kv", service = "redis", peers = ["us"] }]
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = [
      for fc in output.inbound_envoy_config.static_resources.listeners[0].filter_chains : fc.filters[0].typed_config.idle_timeout
    ] == ["3600s", "3600s"]
    error_message = "every chain of the inbound Envoy closes a link idle for 3600s"
  }

  assert {
    condition = [
      for l in output.outbound_envoy_config.static_resources.listeners : l.filter_chains[0].filters[0].typed_config.idle_timeout
    ] == ["3600s"]
    error_message = "every import listener of the outbound Envoy closes a link idle for 3600s"
  }
}

# Metrics: the admin interface on 127.0.0.1, a listener for
# GET /stats/prometheus only, a <service>-metrics service per group.

test "no metrics by default" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      !contains(keys(output.inbound_envoy_config), "admin") &&
      !contains(keys(output.outbound_envoy_config), "admin")
    )
    error_message = "no admin interface without metrics_enabled"
  }

  assert {
    condition = (
      [for l in output.inbound_envoy_config.static_resources.listeners : l.name] == ["link"] &&
      [for l in output.outbound_envoy_config.static_resources.listeners : l.name] == ["us-db"] &&
      [for c in output.inbound_envoy_config.static_resources.clusters : c.name] == ["export_db"] &&
      [for c in output.outbound_envoy_config.static_resources.clusters : c.name] == ["import_us_db"]
    )
    error_message = "no metrics listener and no admin cluster without metrics_enabled"
  }

  assert {
    condition = (
      keys(resource.job["region-link"].group.inbound.network.port) == ["link"] &&
      [for s in resource.job["region-link"].group.inbound.service : s.name] == ["region-link", "region-link-in"] &&
      [for s in resource.job["region-link"].group.outbound.service : s.name] == ["region-link-out", "us-db"]
    )
    error_message = "no metrics port and no metrics service without metrics_enabled"
  }
}

test "metrics in both groups" {
  values = {
    metrics_enabled = true
    host_network    = "public"
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      keys(resource.job["region-link"].group.inbound.network.port) == ["link", "metrics"] &&
      keys(resource.job["region-link"].group.outbound.network.port) == ["metrics"]
    )
    error_message = "each group has the port metrics, the inbound group also the link port; the admin interface is not a port of the group"
  }

  assert {
    condition = alltrue(flatten([
      for g in ["inbound", "outbound"] : [
        for k in ["metrics"] :
        [
          resource.job["region-link"].group[g].network.port[k].static == null,
          resource.job["region-link"].group[g].network.port[k].to == null,
          resource.job["region-link"].group[g].network.port[k].host_network == null,
        ]
      ]
    ]))
    error_message = "the metrics ports are dynamic, on the default network of the node"
  }

  assert {
    condition     = resource.job["region-link"].group.inbound.network.port.link.host_network == "public"
    error_message = "host_network is the link port's"
  }

  assert {
    condition = [
      for s in resource.job["region-link"].group.inbound.service : [s.name, s.port, s.provider, s.tags] if !contains(keys(s), "mtls")
    ] == [["region-link-metrics", "metrics", "nomad", ["metrics"]]]
    error_message = "the inbound group registers <service_name>-metrics on the port metrics, tagged metrics, without mTLS"
  }

  assert {
    condition = [
      for s in resource.job["region-link"].group.outbound.service : [s.name, s.port, s.provider, s.tags] if !contains(keys(s), "mtls")
    ] == [["region-link-out-metrics", "metrics", "nomad", ["metrics"]]]
    error_message = "the outbound group registers <outbound_service>-metrics on the port metrics, tagged metrics, without mTLS"
  }

  assert {
    condition = (
      [for t in resource.job["region-link"].group.inbound.task.link.template : t.data if t.destination == "local/envoy/inbound.json"] == [jsonencode(output.inbound_envoy_config)] &&
      [for t in resource.job["region-link"].group.outbound.task.link.template : t.data if t.destination == "local/envoy/outbound.json"] == [jsonencode(output.outbound_envoy_config)]
    )
    error_message = "the tasks write the configuration with the metrics"
  }
}

test "the admin interface listens on 127.0.0.1 only" {
  values = {
    metrics_enabled = true
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      output.inbound_envoy_config.admin == { address = { socket_address = { address = "127.0.0.1", port_value = 19091 } } } &&
      output.outbound_envoy_config.admin == { address = { socket_address = { address = "127.0.0.1", port_value = 19091 } } }
    )
    error_message = "the admin interface of each Envoy is on 127.0.0.1 and the local port local_port_base + 91"
  }

  assert {
    condition = alltrue([
      for cfg in [output.inbound_envoy_config, output.outbound_envoy_config] :
      [for c in cfg.static_resources.clusters : c if c.name == "norca_envoy_admin"] == [{
        name            = "norca_envoy_admin"
        type            = "STATIC"
        connect_timeout = "1s"
        load_assignment = {
          cluster_name = "norca_envoy_admin"
          endpoints = [{
            lb_endpoints = [{ endpoint = { address = { socket_address = { address = "127.0.0.1", port_value = 19091 } } } }]
          }]
        }
      }]
    ])
    error_message = "the metrics listener reaches the admin interface on 127.0.0.1"
  }
}

test "the metrics listener serves only GET /stats/prometheus" {
  values = {
    metrics_enabled = true
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      [for l in output.inbound_envoy_config.static_resources.listeners : l.name] == ["link", "norca_metrics"] &&
      [for l in output.outbound_envoy_config.static_resources.listeners : l.name] == ["us-db", "norca_metrics"]
    )
    error_message = "each Envoy has the listener norca_metrics after its links"
  }

  assert {
    condition = alltrue([
      for cfg in [output.inbound_envoy_config, output.outbound_envoy_config] :
      [for l in cfg.static_resources.listeners : l.address.socket_address if l.name == "norca_metrics"] == [{ address = "0.0.0.0", port_value = runtime_env("NORCA_PORT_metrics") }]
    ])
    error_message = "the metrics listener is on the port metrics"
  }

  assert {
    condition = alltrue([
      for cfg in [output.inbound_envoy_config, output.outbound_envoy_config] :
      [
        for l in cfg.static_resources.listeners : [
          for fc in l.filter_chains : [
            for f in fc.filters : [f.name, f.typed_config.route_config.virtual_hosts]
          ]
        ] if l.name == "norca_metrics"
        ] == [[[[
          "envoy.filters.network.http_connection_manager",
          [{
            name    = "metrics"
            domains = ["*"]
            routes = [{
              match = {
                path    = "/stats/prometheus"
                headers = [{ name = ":method", string_match = { exact = "GET" } }]
              }
              route = { cluster = "norca_envoy_admin" }
            }]
          }],
      ]]]]
    ])
    error_message = "the one route of the metrics listener is GET /stats/prometheus to the admin interface; every other request finds no route"
  }
}

test "static metrics ports" {
  values = {
    metrics_enabled = true
    metrics_port    = 9102
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.network.port.metrics.static == 9102 &&
      resource.job["region-link"].group.outbound.network.port.metrics.static == 9103 &&
      resource.job["region-link"].group.inbound.network.port.metrics.to == null &&
      resource.job["region-link"].group.outbound.network.port.metrics.to == null &&
      keys(resource.job["region-link"].group.inbound.network.port) == ["link", "metrics"] &&
      keys(resource.job["region-link"].group.outbound.network.port) == ["metrics"]
    )
    error_message = "the inbound metrics listener is on metrics_port, the outbound one on metrics_port + 1; no other port"
  }
}

test "static metrics ports above the dynamic port range fit" {
  values = {
    metrics_enabled = true
    metrics_port    = 32001
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition     = resource.job["region-link"].group.inbound.network.port.metrics.static == 32001
    error_message = "a metrics_port above 32000 fits"
  }
}

test "a metrics port in the dynamic port range is refused" {
  values = {
    metrics_enabled = true
    metrics_port    = 19999
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "metrics_port and metrics_port + 1 (the outbound group's) are in 20000-32000"
}

test "a metrics port among the local ports is refused" {
  values = {
    metrics_enabled = true
    metrics_port    = 18999
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "metrics_port or metrics_port + 1 is one of the local ports"
}

test "a metrics port on the link port is refused" {
  values = {
    metrics_enabled = true
    metrics_port    = 8442
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "metrics_port or metrics_port + 1 is the link port"
}

test "a metrics port is free without metrics" {
  values = {
    metrics_port = 20000
    peers        = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports      = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition     = keys(resource.job["region-link"].group.inbound.network.port) == ["link"]
    error_message = "metrics_port is not checked and not used without metrics_enabled"
  }
}

test "a metrics service that is an import is refused" {
  values = {
    metrics_enabled = true
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports         = [{ peer = "us", service = "db", local_name = "region-link-out-metrics", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "the local names of the imports are different services"
}

test "a metrics service name past 63 characters is refused" {
  values = {
    metrics_enabled = true
    service_name    = "a${join("", [for n in range(55) : "b"])}"
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "service_name and outbound_service have at most 55 characters"
}

# The peers' CA bundles are a Variable, not a part of the job: a new bundle
# changes the Variable only, and the job and its allocations stay.

test "the job holds no CA bundle" {
  values = {
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nUSROOTONE\n-----END CERTIFICATE-----\n" }
      ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nAPROOTONE\n-----END CERTIFICATE-----\n" }
    }
    exports = [{ name = "db", service = "postgres", peers = ["us", "ap"] }]
    imports = [{ peer = "ap", service = "kv", addresses = ["192.0.2.20:8443"] }]
  }

  assert {
    condition     = length(regexall("ROOTONE|BEGIN CERTIFICATE", jsonencode(resource.job["region-link"]))) == 0
    error_message = "no text of a CA bundle is in the job, its templates included"
  }

  assert {
    condition = length(regexall("ROOTONE|BEGIN CERTIFICATE", jsonencode([
      output.inbound_envoy_config, output.outbound_envoy_config, output.peer_ca_secrets,
    ]))) == 0
    error_message = "no text of a CA bundle is in the Envoy files"
  }
}

test "the Variable has one item per peer" {
  namespace = "links"

  values = {
    job_name = "rl"
    peers = {
      us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" }
      ap = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIC\n-----END CERTIFICATE-----\n" }
      jp = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIID\n-----END CERTIFICATE-----\n" }
    }
    exports = [{ name = "db", service = "postgres", peers = ["us", "ap"] }]
  }

  assert {
    condition = (
      resource.variable["peer-cas"].path == "nomad/jobs/rl" &&
      output.peer_ca_variable == "nomad/jobs/rl"
    )
    error_message = "the Variable is at the path of the job, which its tasks read by their workload identity"
  }

  assert {
    condition = resource.variable["peer-cas"].items == {
      us = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n"
      ap = "-----BEGIN CERTIFICATE-----\nMIIC\n-----END CERTIFICATE-----\n"
      jp = "-----BEGIN CERTIFICATE-----\nMIID\n-----END CERTIFICATE-----\n"
    }
    error_message = "one item per peer, its CA bundle"
  }

  assert {
    condition     = !issensitive(resource.variable["peer-cas"].items.us)
    error_message = "the bundles are public, not secret items"
  }

  assert {
    condition = [
      for t in resource.job["region-link"].group.inbound.task.link.template : t.data if t.destination == "local/peers/us.pem"
    ] == ["{{ with nomadVar \"nomad/jobs/rl\" }}{{ (index . \"us\").Value }}{{ end }}"]
    error_message = "the task reads the bundle from the Variable at the job's path"
  }
}

test "the SDS file of a peer's bundle" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = output.peer_ca_secrets.us == {
      resources = [{
        "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.Secret"
        name    = "peer-ca-us"
        validation_context = {
          trusted_ca        = { filename = "${runtime_env("NORCA_TASK_DIR")}/peers/us.pem" }
          watched_directory = { path = "${runtime_env("NORCA_TASK_DIR")}/peers" }
        }
      }]
    }
    error_message = "the secret peer-ca-<peer> names the bundle's file and watches the directory of the bundles"
  }

  assert {
    condition = alltrue([
      for g in ["inbound", "outbound"] :
      [for t in resource.job["region-link"].group[g].task.link.template : [t.data, contains(keys(t), "change_mode")] if t.destination == "local/envoy/peer-ca-us.json"] == [[jsonencode(output.peer_ca_secrets.us), false]]
    ])
    error_message = "each group's task writes the SDS file of the peer, a part of the job (default change mode)"
  }

  assert {
    condition = alltrue([
      for g in ["inbound", "outbound"] :
      [for t in resource.job["region-link"].group[g].task.link.template : t.change_mode if t.destination == "local/peers/us.pem"] == ["noop"]
    ])
    error_message = "a new bundle restarts nothing: Envoy reads it again through SDS"
  }

  assert {
    condition = (
      !contains(keys(output.inbound_envoy_config.static_resources.listeners[0].filter_chains[0].transport_socket.typed_config.common_tls_context), "validation_context") &&
      !contains(keys(output.outbound_envoy_config.static_resources.clusters[0].transport_socket.typed_config.common_tls_context), "validation_context")
    )
    error_message = "no static trusted CA: only the combined validation context"
  }
}

test "a link port in the dynamic port range on a host network is refused" {
  values = {
    port         = 20443
    host_network = "public"
    peers        = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports      = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "with host_network, port is in 20000-32000"
}

test "a link port in the dynamic port range on the default network fits" {
  values = {
    port    = 20443
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition     = resource.job["region-link"].group.inbound.network.port.link.static == 20443
    error_message = "on the default network the scheduler keeps the dynamic ports away from the static link port"
  }
}

test "a static metrics port in the dynamic port range on a host network is refused" {
  values = {
    host_network    = "public"
    metrics_enabled = true
    metrics_port    = 20100
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "metrics_port and metrics_port + 1 (the outbound group's) are in 20000-32000"
}

test "the admin interface follows local_port_base" {
  values = {
    metrics_enabled = true
    local_port_base = 12000
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = alltrue([
      for cfg in [output.inbound_envoy_config, output.outbound_envoy_config] :
      cfg.admin.address.socket_address.port_value == 12091 &&
      [for c in cfg.static_resources.clusters : c.load_assignment.endpoints[0].lb_endpoints[0].endpoint.address.socket_address.port_value if c.name == "norca_envoy_admin"] == [12091]
    ])
    error_message = "the admin interface and the cluster of the metrics listener are on local_port_base + 91"
  }

  assert {
    condition = !contains(concat(
      [output.import_routes[0].port],
      [for c in output.export_chains : c.upstream_port],
      [for s in resource.job["region-link"].group.inbound.service[1].mtls.upstream : s.local_port],
    ), 12091)
    error_message = "the admin port is no local port of an export or an import"
  }
}

test "a static metrics port on the admin port is refused" {
  values = {
    metrics_enabled = true
    metrics_port    = 19091
    peers           = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "metrics_port or metrics_port + 1 is one of the local ports"
}

test "a link port on the admin port is refused" {
  values = {
    port    = 19091
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "port is one of the local ports"
}

test "an import of IP addresses tries each gateway, at most three" {
  values = {
    peers = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [
      { peer = "us", service = "a", addresses = ["192.0.2.10:8443"] },
      { peer = "us", service = "b", addresses = ["192.0.2.10:8443", "192.0.2.11:8443"] },
      { peer = "us", service = "c", addresses = ["192.0.2.10:8443", "192.0.2.11:8443", "192.0.2.12:8443", "192.0.2.13:8443"] },
    ]
  }

  assert {
    condition = [
      for l in output.outbound_envoy_config.static_resources.listeners : l.filter_chains[0].filters[0].typed_config.max_connect_attempts
    ] == [1, 2, 3]
    error_message = "one attempt per gateway address, at most three"
  }
}

test "an import with a DNS name tries three times" {
  values = {
    peers = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    imports = [
      { peer = "us", service = "a", addresses = ["gw.us.example:8443"] },
      { peer = "us", service = "b", addresses = ["192.0.2.10:8443", "gw.us.example:8443"] },
      { peer = "us", service = "c", addresses = ["10.0.0.1.example:8443"] },
    ]
  }

  assert {
    condition = [
      for l in output.outbound_envoy_config.static_resources.listeners : l.filter_chains[0].filters[0].typed_config.max_connect_attempts
    ] == [3, 3, 3]
    error_message = "a DNS name may resolve to several gateways: three attempts"
  }
}
