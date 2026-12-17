# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The values of a link and what the module derives from them. The tests read
# the derived values through the outputs: an assertion reads var, rigger,
# resource and output, not local.

test "a key of peers no link names is refused" {
  values = {
    peers   = { ap = { namespace = "links" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "a key of peers is a region no export or import links with"
}

test "a key of peers matches its region in lower case" {
  values = {
    peers   = { US = { namespace = "links" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition     = output.peer_spiffe_outbound["us"] == "spiffe://us.link/ns/links/job/region-link/group/outbound"
    error_message = "the override of US applies to the peer us"
  }
}

test "two imports with one local name are refused" {
  values = {
    exports = []
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "us", service = "cache", local_name = "us-db", addresses = ["192.0.2.10:8443"] },
    ]
  }

  expect_error = "two imports have the same local_name (an empty local_name is <lower-case peer>-<service>)"
}

test "a key of peers that is not a region name is refused" {
  values = {
    peers   = { "us east" = { namespace = "links" } }
    exports = [{ name = "db", service = "postgres", peers = ["us east"] }]
  }

  expect_error = "var.peers has the key \"us east\", which does not match ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$"
}

test "a peer region name of 64 characters is refused" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = [join("", [for n in range(64) : "a"])] }]
  }

  expect_error = "is not one DNS label of letters, digits and -"
}

test "a peer region name of 63 characters fits" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = [join("", [for n in range(63) : "a"])] }]
  }

  assert {
    condition     = output.link_trust_domain[join("", [for n in range(63) : "a"])] == "${join("", [for n in range(63) : "a"])}.link"
    error_message = "a region name of 63 characters is a DNS label"
  }
}

test "an own region name of 64 characters is refused" {
  region = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "the name of this region is not one DNS label of letters, digits and -"
}

test "a peer region name with a - at an end is refused" {
  values = {
    exports = []
    imports = [{ peer = "us-", service = "db", local_name = "us-db", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "is not one DNS label of letters, digits and -"
}

test "an own region name of dots only is refused" {
  region = ".."

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "the name of this region is not one DNS label of letters, digits and -"
}

test "peers that differ in case only are refused" {
  values = {
    peers = {
      us = { namespace = "a" }
      US = { namespace = "b" }
    }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "two keys of peers, or two peers of an export, differ in case only"
}

test "two peers of an export that differ in case only are refused" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us", "US"] }]
  }

  expect_error = "two keys of peers, or two peers of an export, differ in case only"
}

test "a job named . is refused" {
  values = {
    peers   = { us = { job = "." } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "var.peers[\"us\"].job is \".\", which does not match"
}

test "a group named .. is refused" {
  values = {
    peers = {
      us = { inbound_group = ".." }
      ap = { outbound_group = ".." }
    }
    exports = [{ name = "db", service = "postgres", peers = ["us", "ap"] }]
  }

  expect_error = "var.peers[\"us\"].inbound_group is \"..\", which does not match"
}

test "an outbound group named .. is refused" {
  values = {
    peers   = { ap = { outbound_group = ".." } }
    exports = [{ name = "db", service = "postgres", peers = ["ap"] }]
  }

  expect_error = "var.peers[\"ap\"].outbound_group is \"..\", which does not match"
}

test "a trust_domain of 0.1.0 is refused" {
  values = {
    peers   = { us = { trust_domain = "us.norca" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "trust_domain is gone in 0.2.0"
}

test "segments with dots that are not . or .." {
  values = {
    peers = {
      us = {
        job            = "..."
        inbound_group  = ".in"
        outbound_group = "out.v2"
      }
    }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition     = output.peer_spiffe_inbound["us"] == "spiffe://us.link/ns/default/job/.../group/.in"
    error_message = "a segment of dots and other characters is a SPIFFE segment"
  }
}

test "the own region is not a peer" {
  region = "eu"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["EU"] }]
  }

  expect_error = "an export or an import names the own region as its peer"
}

test "the own region is not the peer of an import" {
  region = "EU"

  values = {
    exports = []
    imports = [{ peer = "eu", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "an export or an import names the own region as its peer"
}

test "an own region name with a space is refused" {
  region = "eu west"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "the name of this region is not one DNS label of letters, digits and -"
}

test "an import without an address is refused" {
  values = {
    exports = []
    imports = [{ peer = "us", service = "db", addresses = [] }]
  }

  expect_error = "var.imports[0].addresses has 0 items, fewer than 1"
}

test "an address with port 0 is refused" {
  values = {
    exports = []
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:0"] }]
  }

  expect_error = "var.imports[0].addresses[0] is \"192.0.2.10:0\", which does not match"
}

test "an address with port 99999 is refused" {
  values = {
    exports = []
    imports = [{ peer = "us", service = "db", addresses = ["gw.us.example:99999"] }]
  }

  expect_error = "var.imports[0].addresses[0] is \"gw.us.example:99999\", which does not match"
}

test "addresses with ports 1 to 65535" {
  values = {
    exports = []
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:1", "gw.us.example:65535"] }]
  }

  assert {
    condition     = length(output.import_routes[0].addresses) == 2
    error_message = "ports 1 and 65535 are addresses"
  }
}

test "an IPv6 address is refused" {
  values = {
    exports = []
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443", "[2001:db8::1]:8443"] }]
  }

  expect_error = "an address of an import is an IPv6 address: the link Envoys run in the IPv4-only bridge network of their group"
}

test "a default local name that is not a service name is refused" {
  values = {
    exports = []
    imports = [{ peer = join("", [for n in range(62) : "a"]), service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "the local_name of an import (<lower-case peer>-<service> when empty) is not a service name"
}

test "a local name that is a service of the module is refused" {
  values = {
    exports = []
    imports = [{ peer = "us", service = "db", local_name = "region-link-out", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "service_name, inbound_mesh_service, outbound_service, the metrics services (<service_name>-metrics and <outbound_service>-metrics with metrics_enabled) and the local names of the imports are different services"
}

test "two services of the module with one name are refused" {
  values = {
    inbound_mesh_service = "region-link"
    exports              = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "service_name, inbound_mesh_service, outbound_service, the metrics services (<service_name>-metrics and <outbound_service>-metrics with metrics_enabled) and the local names of the imports are different services"
}

# 89 exports would be more than the 64 KiB of the link table's Variable; the
# last export port, local_port_base + 89, is reached by a pinned port.
test "the last export port fits" {
  values = {
    exports = [{ name = "e", service = "s", peers = ["us"], local_port = 19089 }]
  }

  assert {
    condition     = output.export_chains[0].upstream_port == 19089
    error_message = "the last export port is local_port_base + 89"
  }
}

test "90 exports are refused" {
  values = {
    exports = [for n in range(90) : { name = "e${n}", service = "s${n}", peers = ["us"] }]
  }

  expect_error = "at most 89 exports"
}

test "the highest local port base fits" {
  values = {
    exports         = []
    local_port_base = 65000
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = resource.job["region-link"].group.outbound.network.port.imports.to == 65100
    error_message = "the port imports maps to local_port_base + 100"
  }
}

test "too little CPU for Envoy is refused" {
  values = {
    envoy_resources = { cpu = 10, memory = 128 }
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "envoy_resources: cpu is a whole number of at least 20"
}

test "exec without an Envoy binary is refused" {
  values = {
    envoy_driver = "exec"
    exports      = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "envoy_driver = \"exec\" needs envoy_binary"
}

test "a link port among the local ports is refused" {
  values = {
    port    = 19001
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "port is one of the local ports"
}

test "local_name defaults to <peer>-<service>" {
  values = {
    exports = []
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = output.import_routes[0].local_name == "us-db"
    error_message = "an import without local_name is the local service <peer>-<service>"
  }
}

test "the default local_name has the peer in lower case" {
  values = {
    exports = []
    imports = [{ peer = "US", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = output.import_routes[0].local_name == "us-db" && output.import_routes[0].sni == "db.global.us.link"
    error_message = "the default local_name writes the peer in lower case, as the SNI does"
  }
}

test "the link trust domain of a region" {
  region = "EU-West"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["US-East", "ap"] }]
  }

  assert {
    condition     = output.link_trust_domain == { eu-west = "eu-west.link", us-east = "us-east.link", ap = "ap.link" }
    error_message = "the link trust domain of a region is its name in lower case, then .link"
  }

  assert {
    condition     = output.export_chains[0].sni == "db.us-east.eu-west.link"
    error_message = "the SNI names hold the region names in lower case"
  }
}

test "the identities of a peer" {
  values = {
    peers = {
      ap = {
        namespace      = "links"
        job            = "link"
        inbound_group  = "in"
        outbound_group = "out"
      }
    }
    exports = [{ name = "db", service = "postgres", peers = ["us", "ap"] }]
  }

  assert {
    condition     = output.peer_spiffe_outbound["us"] == "spiffe://us.link/ns/default/job/region-link/group/outbound"
    error_message = "a peer's link client is the outbound group of its region-link job in default"
  }

  assert {
    condition     = output.peer_spiffe_inbound["us"] == "spiffe://us.link/ns/default/job/region-link/group/inbound"
    error_message = "a peer's link gateway is the inbound group of its region-link job in default"
  }

  assert {
    condition = (
      output.peer_spiffe_outbound["ap"] == "spiffe://ap.link/ns/links/job/link/group/out" &&
      output.peer_spiffe_inbound["ap"] == "spiffe://ap.link/ns/links/job/link/group/in"
    )
    error_message = "the namespace, job and groups of a peer are its own"
  }
}

test "sni names export, caller and receiver" {
  region = "eu"

  values = {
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
      [for c in output.export_chains : c.peer_spiffe] == [
        "spiffe://us.link/ns/default/job/region-link/group/outbound",
        "spiffe://ap.link/ns/default/job/region-link/group/outbound",
        "spiffe://us.link/ns/default/job/region-link/group/outbound",
      ] &&
      [for r in output.import_routes : r.peer_spiffe] == [
        "spiffe://us.link/ns/default/job/region-link/group/inbound",
        "spiffe://ap.link/ns/default/job/region-link/group/inbound",
      ]
    )
    error_message = "a chain admits the link identity of its peer's outbound group, a route verifies its peer's inbound group"
  }

  assert {
    condition     = output.import_routes[1].local_name == "kv-asia" && output.import_routes[1].addresses == ["gw.ap.example:8443"]
    error_message = "an import keeps its local_name and addresses"
  }
}

test "the local ports" {
  values = {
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
    condition = (
      resource.job["region-link"].group.outbound.network.port.imports.to == 19100 &&
      output.link_tables.outbound.listeners.resources[0].address.socket_address.port_value == 19100
    )
    error_message = "every import is on the port imports, local_port_base + 100 in the network namespace"
  }
}

test "another local port base" {
  values = {
    local_port_base = 40000
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = output.export_chains[0].upstream_port == 40001 && resource.job["region-link"].group.outbound.network.port.imports.to == 40100
    error_message = "the local ports follow local_port_base"
  }
}

# Without links the job would have no group, which Norca refuses at
# install. exports has no default, so that the install without values, which
# Rigger checks, is not one that links nothing.
test "a release without values is refused" {
  expect_error = "The variable \"exports\" has no default"
}

test "a release without links is refused" {
  values = {
    exports = []
  }

  expect_error = "exports and imports are both empty"
}

test "peers without links are refused" {
  values = {
    exports = []
    peers   = { us = { namespace = "links" } }
  }

  expect_error = "exports and imports are both empty"
}

test "one import is a release" {
  values = {
    exports = []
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
    exports = [for n in range(40) : { name = "e${n}", service = "s${n}", peers = ["us"], local_port = n == 39 ? 19089 : null }]
    imports = [for n in range(3) : { peer = "us", service = "s${n}", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.service[1].port == "19000" &&
      alltrue([for c in output.export_chains : c.upstream_port >= 19001 && c.upstream_port < 20000]) &&
      resource.job["region-link"].group.outbound.service[0].port == "19090" &&
      resource.job["region-link"].group.outbound.network.port.imports.to == 19100
    )
    error_message = "the local ports start at 19000 and end below 20000"
  }
}

test "local ports in the dynamic port range are refused" {
  values = {
    local_port_base = 21000
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "the local ports (local_port_base to local_port_base + 100) overlap 20000-32000"
}

test "local ports that reach into the dynamic port range are refused" {
  values = {
    exports         = []
    local_port_base = 19900
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "overlap 20000-32000"
}

test "local ports up to the dynamic port range fit" {
  values = {
    exports         = []
    local_port_base = 19899
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = resource.job["region-link"].group.outbound.network.port.imports.to == 19999
    error_message = "the port of the imports listener is 19999"
  }
}

test "local ports above the dynamic port range fit" {
  values = {
    local_port_base = 32001
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      resource.job["region-link"].group.inbound.service[1].port == "32001" &&
      output.export_chains[0].upstream_port == 32002 &&
      resource.job["region-link"].group.outbound.service[0].port == "32091" &&
      resource.job["region-link"].group.outbound.network.port.imports.to == 32101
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
    exports        = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "distinct_hosts = false with more than one instance of a group that has a static port"
}

test "more outbound instances with a static metrics port without distinct_hosts are refused" {
  values = {
    exports         = []
    outbound_count  = 2
    distinct_hosts  = false
    metrics_enabled = true
    metrics_port    = 9100
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "distinct_hosts = false with more than one instance of a group that has a static port"
}

test "an inbound_count without exports does not need distinct_hosts" {
  values = {
    exports        = []
    inbound_count  = 2
    outbound_count = 2
    distinct_hosts = false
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
      ap = { namespace = "links", job = "rl" }
    }
    exports = [
      { name = "db", service = "postgres", peers = ["us", "ap"] },
      { name = "cache", service = "redis", peers = ["us"] },
    ]
  }

  assert {
    condition = [
      for fc in output.link_tables.inbound.listeners.resources[0].filter_chains :
      fc.filter_chain_match.server_names
    ] == [["db.us.eu.link"], ["db.ap.eu.link"], ["cache.us.eu.link"]]
    error_message = "three chains, by SNI <export>.<peer>.<own region>.link"
  }

  assert {
    condition = alltrue([
      for fc in output.link_tables.inbound.listeners.resources[0].filter_chains :
      fc.transport_socket.typed_config.common_tls_context.combined_validation_context.validation_context_sds_secret_config == {
        name       = "link-bundle"
        sds_config = { path_config_source = { path = "@@NORCA_TASK_DIR@@/envoy/sds-link-bundle.json" }, resource_api_version = "V3" }
      }
    ])
    error_message = "each chain trusts the link bundle only (the root of the region link CA), through its SDS file"
  }

  assert {
    condition = [
      for fc in output.link_tables.inbound.listeners.resources[0].filter_chains :
      fc.transport_socket.typed_config.common_tls_context.combined_validation_context.default_validation_context
      ] == [
      { match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = "spiffe://us.link/ns/default/job/region-link/group/outbound" } }] },
      { match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = "spiffe://ap.link/ns/links/job/rl/group/outbound" } }] },
      { match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = "spiffe://us.link/ns/default/job/region-link/group/outbound" } }] },
    ]
    error_message = "each chain admits exactly the link SPIFFE ID of its peer's outbound group, by its URI SAN"
  }

  assert {
    condition = [
      for fc in output.link_tables.inbound.listeners.resources[0].filter_chains :
      [for f in fc.filters : [f.name, f.typed_config.cluster]]
    ] == [[["envoy.filters.network.tcp_proxy", "export_db"]], [["envoy.filters.network.tcp_proxy", "export_db"]], [["envoy.filters.network.tcp_proxy", "export_cache"]]]
    error_message = "each chain is a TCP proxy to the cluster of its export"
  }

  assert {
    condition = {
      for c in output.link_tables.inbound.clusters.resources :
      c.name => [for e in c.load_assignment.endpoints[0].lb_endpoints : e.endpoint.address.socket_address]
      } == {
      export_db    = [{ address = "127.0.0.1", port_value = 19001 }]
      export_cache = [{ address = "127.0.0.1", port_value = 19002 }]
    }
    error_message = "the cluster of an export is its local port on 127.0.0.1"
  }

  assert {
    condition = (
      [for r in output.link_tables.inbound.listeners.resources : [r["@type"], r.name, r.address.socket_address]] == [
        ["type.googleapis.com/envoy.config.listener.v3.Listener", "link", { address = "0.0.0.0", port_value = 8443 }],
      ] &&
      !contains(keys(output.link_tables.inbound.listeners.resources[0]), "default_filter_chain") &&
      alltrue([for c in output.link_tables.inbound.clusters.resources : c["@type"] == "type.googleapis.com/envoy.config.cluster.v3.Cluster"])
    )
    error_message = "one listener on the link port, and no chain for a name no export has"
  }
}

# Envoy keeps the connections of the chains a link change leaves alone only
# when nothing at the listener level changes: the listener's fields other
# than its chains are fixed by the module's settings.
test "the link listener does not depend on the link table" {
  values = {
    exports = [
      { name = "db", service = "postgres", peers = ["us", "ap"] },
      { name = "cache", service = "redis", peers = ["jp"] },
    ]
  }

  assert {
    condition = (
      keys(output.link_tables.inbound.listeners.resources[0]) == ["@type", "address", "filter_chains", "listener_filters", "name"] &&
      output.link_tables.inbound.listeners.resources[0].listener_filters == [{
        name         = "envoy.filters.listener.tls_inspector"
        typed_config = { "@type" = "type.googleapis.com/envoy.extensions.filters.listener.tls_inspector.v3.TlsInspector" }
      }]
    )
    error_message = "the listener has its name, address and TLS inspector, then the chains of the links"
  }
}

test "the Envoy files are the configuration as JSON" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition = {
      for t in resource.job["region-link"].group.inbound.task.link.template : t.destination => t.data if !can(regex("/xds/", t.destination))
      } == {
      "local/envoy/inbound.json"         = jsonencode(output.inbound_envoy_config)
      "local/envoy/sds-link-cert.json"   = jsonencode(output.envoy_link_cert_secret)
      "local/envoy/sds-link-bundle.json" = jsonencode(output.envoy_link_bundle_secret)
    }
    error_message = "the task writes the bootstrap and the SDS files of the link certificate and the link bundle from the configuration the tests read"
  }

  assert {
    condition = resource.variable["links"]["inbound"].items == {
      listeners = jsonencode(output.link_tables.inbound.listeners)
      clusters  = jsonencode(output.link_tables.inbound.clusters)
    }
    error_message = "the Variable holds the LDS and CDS files the tests read"
  }
}

test "the link table reaches Envoy from the Variable" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition = {
      for t in resource.job["region-link"].group.inbound.task.link.template : t.destination => [t.data, t.change_mode] if can(regex("/xds/", t.destination))
      } == {
      "local/envoy/xds/cds.json" = ["{{ with nomadVar \"nomad/jobs/region-link/inbound\" }}{{ (index . \"clusters\").Value | replaceAll \"@@NORCA_SECRETS_DIR@@\" (env \"NORCA_SECRETS_DIR\" | toJSON | trimPrefix \"\\\"\" | trimSuffix \"\\\"\") | replaceAll \"@@NORCA_TASK_DIR@@\" (env \"NORCA_TASK_DIR\" | toJSON | trimPrefix \"\\\"\" | trimSuffix \"\\\"\") }}{{ end }}", "noop"]
      "local/envoy/xds/lds.json" = ["{{ with nomadVar \"nomad/jobs/region-link/inbound\" }}{{ (index . \"listeners\").Value | replaceAll \"@@NORCA_SECRETS_DIR@@\" (env \"NORCA_SECRETS_DIR\" | toJSON | trimPrefix \"\\\"\" | trimSuffix \"\\\"\") | replaceAll \"@@NORCA_TASK_DIR@@\" (env \"NORCA_TASK_DIR\" | toJSON | trimPrefix \"\\\"\" | trimSuffix \"\\\"\") }}{{ end }}", "noop"]
    }
    error_message = "the LDS and CDS files are the items of the Variable, the task's directory filled in, written without a restart or a signal"
  }

  assert {
    condition = output.inbound_envoy_config.dynamic_resources == {
      lds_config = {
        path_config_source   = { path = "${runtime_env("NORCA_TASK_DIR")}/envoy/xds/lds.json", watched_directory = { path = "${runtime_env("NORCA_TASK_DIR")}/envoy/xds" } }
        resource_api_version = "V3"
      }
      cds_config = {
        path_config_source   = { path = "${runtime_env("NORCA_TASK_DIR")}/envoy/xds/cds.json", watched_directory = { path = "${runtime_env("NORCA_TASK_DIR")}/envoy/xds" } }
        resource_api_version = "V3"
      }
    }
    error_message = "Envoy reads its listeners and clusters from the files of local/envoy/xds and reads them again when a file is moved in"
  }

  assert {
    condition     = output.inbound_envoy_config.static_resources == { listeners = [], clusters = [] }
    error_message = "without metrics, the bootstrap has no static listener or cluster: the links are all dynamic"
  }
}

test "client certificates are required" {
  values = {
    exports = [
      { name = "db", service = "postgres", peers = ["us", "ap"] },
      { name = "cache", service = "redis", peers = ["us"] },
    ]
  }

  assert {
    condition = [
      for fc in output.link_tables.inbound.listeners.resources[0].filter_chains :
      fc.transport_socket.typed_config.require_client_certificate
    ] == [true, true, true]
    error_message = "every chain requires a client certificate"
  }
}

test "the link certificate through file SDS with a watched directory" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition = output.envoy_link_cert_secret.resources == [{
      "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.Secret"
      name    = "link"
      tls_certificate = {
        certificate_chain = { filename = "${runtime_env("NORCA_SECRETS_DIR")}/mtls/link-cert.pem" }
        private_key       = { filename = "${runtime_env("NORCA_SECRETS_DIR")}/mtls/link-key.pem" }
        watched_directory = { path = "${runtime_env("NORCA_SECRETS_DIR")}/mtls" }
      }
    }]
    error_message = "the secret names the link certificate and key of the mtls hook and watches their directory"
  }

  assert {
    condition = output.envoy_link_bundle_secret.resources == [{
      "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.Secret"
      name    = "link-bundle"
      validation_context = {
        trusted_ca        = { filename = "${runtime_env("NORCA_SECRETS_DIR")}/mtls/link-bundle.pem" }
        watched_directory = { path = "${runtime_env("NORCA_SECRETS_DIR")}/mtls" }
      }
    }]
    error_message = "the secret names the link bundle of the mtls hook and watches its directory"
  }

  assert {
    condition = [
      for fc in output.link_tables.inbound.listeners.resources[0].filter_chains :
      fc.transport_socket.typed_config.common_tls_context.tls_certificate_sds_secret_configs
      ] == [[{
        name       = "link"
        sds_config = { path_config_source = { path = "@@NORCA_TASK_DIR@@/envoy/sds-link-cert.json" }, resource_api_version = "V3" }
    }]]
    error_message = "the chains serve the link certificate from the SDS file"
  }

  assert {
    condition = output.inbound_envoy_config.node == {
      id      = "${runtime_env("NORCA_ALLOC_ID")}-${runtime_env("NORCA_TASK_NAME")}"
      cluster = "region-link"
    }
    error_message = "SDS from a file needs the node id and cluster of Envoy"
  }
}

test "the link services get link certificates" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports = [{ peer = "us", service = "kv", addresses = ["192.0.2.20:8443"] }]
  }

  assert {
    condition = [
      for g in ["inbound", "outbound"] : [
        for s in resource.job["region-link"].group[g].service : [s.name, s.mtls.mode, s.mtls.link == true] if contains(keys(s), "mtls")
      ]
      ] == [
      [["region-link", "app", true], ["region-link-in", "sidecar", false]],
      [["region-link-out", "app", true], ["us-kv", "app", false]],
    ]
    error_message = "the app-mode services of the link Envoys, and only they, ask for the link certificate of their group"
  }
}

# The outbound group: each import is a local app-mode service on the port
# imports, where the outbound link Envoy takes the mesh clients' streams;
# the Envoy carries them over mTLS to the peer's link gateways.

test "no imports, no outbound group" {
  values = {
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
    exports = []
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "us", service = "db", local_name = "us-db-2", addresses = ["192.0.2.11:8443"] },
    ]
  }

  expect_error = "two imports name one service of one peer"
}

test "no static port for imports" {
  values = {
    exports = []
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
    condition     = [for k, p in resource.job["region-link"].group.outbound.network.port : k if p.static != null || p.host_network != null] == []
    error_message = "the outbound group has no static port and no port on a host network: the mesh clients reach the imports on a dynamic port"
  }

  assert {
    condition = {
      for s in resource.job["region-link"].group.outbound.service : s.name => s.port if s.name != "region-link-out"
    } == { us-db = "imports", kv-asia = "imports" }
    error_message = "the imports are on the port imports"
  }
}

test "an import is an app-mode service without upstreams" {
  namespace = "links"

  values = {
    exports = []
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
      ["us-db", "imports", "nomad", "app"],
      ["cache-us", "imports", "nomad", "app"],
    ]
    error_message = "the app mode service outbound_service on local_port_base + 90, then one app-mode service per import on the port imports, by its local name"
  }

  assert {
    condition     = [for s in resource.job["region-link"].group.outbound.service : s.mtls.upstream] == [{}, {}, {}]
    error_message = "the services of the outbound group have no upstreams"
  }
}

test "an import goes to the peer gateway" {
  region = "eu"

  values = {
    exports = []
    peers = {
      ap = { namespace = "links", job = "rl", inbound_group = "in" }
    }
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443", "gw2.us.example:9443"] },
      { peer = "ap", service = "kv", local_name = "kv-asia", addresses = ["198.51.100.7:8443"] },
    ]
  }

  assert {
    condition = [
      for fc in output.link_tables.outbound.listeners.resources[0].filter_chains : [fc.name, fc.filters[1].name, fc.filters[1].typed_config.cluster]
      ] == [
      ["us-db", "envoy.filters.network.tcp_proxy", "import_us_db"],
      ["kv-asia", "envoy.filters.network.tcp_proxy", "import_ap_kv"],
    ]
    error_message = "one chain per import, a TCP proxy to the cluster import_<peer>_<service>"
  }

  assert {
    condition     = [for c in output.link_tables.outbound.clusters.resources : [c.name, c.cluster_type.name]] == [["import_us_db", "envoy.cluster.dns"], ["import_ap_kv", "envoy.cluster.dns"]]
    error_message = "one DNS cluster per import, in the form of Envoy's cluster extension"
  }

  assert {
    condition = alltrue([for c in output.link_tables.outbound.clusters.resources : c.cluster_type.typed_config == {
      "@type"                          = "type.googleapis.com/envoy.extensions.clusters.dns.v3.DnsCluster"
      dns_refresh_rate                 = "5s"
      dns_lookup_family                = "V4_ONLY"
      all_addresses_in_single_endpoint = false
    }])
    error_message = "the bridge network is IPv4 only: a DNS name of a gateway resolves to its A records, each a gateway of its own, every 5 seconds"
  }

  # The top-level DNS fields of a cluster are deprecated in Envoy.
  assert {
    condition = alltrue([
      for c in output.link_tables.outbound.clusters.resources :
      length(setintersection(keys(c), ["type", "dns_lookup_family", "dns_refresh_rate", "respect_dns_ttl", "dns_resolution_config", "typed_dns_resolver_config"])) == 0
    ])
    error_message = "no cluster has a top-level cluster type or DNS field"
  }

  assert {
    condition = {
      for c in output.link_tables.outbound.clusters.resources :
      c.name => [for e in c.load_assignment.endpoints[0].lb_endpoints : e.endpoint.address.socket_address]
      } == {
      import_us_db = [{ address = "192.0.2.10", port_value = 8443 }, { address = "gw2.us.example", port_value = 9443 }]
      import_ap_kv = [{ address = "198.51.100.7", port_value = 8443 }]
    }
    error_message = "the cluster of an import has every address of the import"
  }

  assert {
    condition = alltrue([
      for c in output.link_tables.outbound.clusters.resources :
      length(c.health_checks) == 1 && c.health_checks[0].tcp_health_check == {}
    ])
    error_message = "each cluster checks its gateways with a TCP health check"
  }

  # A TLS check would pass the gateway's chain and open a connection to the
  # exported service at each check.
  assert {
    condition = alltrue([
      for c in output.link_tables.outbound.clusters.resources :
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
      for c in output.link_tables.outbound.clusters.resources :
      [for e in c.load_assignment.endpoints[0].lb_endpoints : !contains(keys(e), "metadata")]
    ]))
    error_message = "no endpoint selects the plain socket: the links take the TLS socket of the cluster"
  }

  assert {
    condition = [
      for c in output.link_tables.outbound.clusters.resources :
      [c.transport_socket.name, c.transport_socket.typed_config["@type"], c.transport_socket.typed_config.sni]
      ] == [
      ["envoy.transport_sockets.tls", "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.UpstreamTlsContext", "db.eu.us.link"],
      ["envoy.transport_sockets.tls", "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.UpstreamTlsContext", "kv.eu.ap.link"],
    ]
    error_message = "the link to an import is TLS with the SNI <service>.<own region>.<peer>.link"
  }

  assert {
    condition = [
      for c in output.link_tables.outbound.clusters.resources :
      c.transport_socket.typed_config.common_tls_context.tls_certificate_sds_secret_configs
      ] == [for i in range(2) : [{
        name       = "link"
        sds_config = { path_config_source = { path = "@@NORCA_TASK_DIR@@/envoy/sds-link-cert.json" }, resource_api_version = "V3" }
    }]]
    error_message = "the client certificate is the link certificate, from its SDS file"
  }

  assert {
    condition = [
      for c in output.link_tables.outbound.clusters.resources :
      c.transport_socket.typed_config.common_tls_context.combined_validation_context.validation_context_sds_secret_config.name
    ] == ["link-bundle", "link-bundle"]
    error_message = "each import trusts the link bundle only, through its SDS secret"
  }

  assert {
    condition = [
      for c in output.link_tables.outbound.clusters.resources :
      c.transport_socket.typed_config.common_tls_context.combined_validation_context.default_validation_context
      ] == [
      { match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = "spiffe://us.link/ns/default/job/region-link/group/inbound" } }] },
      { match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = "spiffe://ap.link/ns/links/job/rl/group/in" } }] },
    ]
    error_message = "each import admits exactly the link SPIFFE ID of its peer's inbound group"
  }
}

test "the outbound task" {
  values = {
    exports = []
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
    exports         = []
    envoy_image     = "docker.io/envoyproxy/envoy:v1.40.1"
    envoy_log_level = "debug"
    outbound_count  = 3
    distinct_hosts  = false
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
    exports      = []
    envoy_driver = "exec"
    envoy_binary = "/usr/local/bin/envoy"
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
    exports = []
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = {
      for t in resource.job["region-link"].group.outbound.task.link.template : t.destination => t.data if !can(regex("/xds/", t.destination))
      } == {
      "local/envoy/outbound.json"        = jsonencode(output.outbound_envoy_config)
      "local/envoy/sds-link-cert.json"   = jsonencode(output.envoy_link_cert_secret)
      "local/envoy/sds-link-bundle.json" = jsonencode(output.envoy_link_bundle_secret)
      "local/envoy/sds-cert.json"        = jsonencode(output.envoy_cert_secret)
      "local/envoy/sds-bundle.json"      = jsonencode(output.envoy_bundle_secret)
    }
    error_message = "the task writes the bootstrap, the SDS files of the link certificate and the link bundle, and those of the workload certificate and bundle, from the configuration the tests read"
  }

  assert {
    condition = (
      resource.variable["links"]["outbound"].path == "nomad/jobs/region-link/outbound" &&
      resource.variable["links"]["outbound"].items == {
        listeners = jsonencode(output.link_tables.outbound.listeners)
        clusters  = jsonencode(output.link_tables.outbound.clusters)
      }
    )
    error_message = "the Variable nomad/jobs/<job>/outbound holds the LDS and CDS files the tests read"
  }

  assert {
    condition = {
      for t in resource.job["region-link"].group.outbound.task.link.template : t.destination => [t.data, t.change_mode] if can(regex("/xds/", t.destination))
      } == {
      "local/envoy/xds/cds.json" = ["{{ with nomadVar \"nomad/jobs/region-link/outbound\" }}{{ (index . \"clusters\").Value | replaceAll \"@@NORCA_SECRETS_DIR@@\" (env \"NORCA_SECRETS_DIR\" | toJSON | trimPrefix \"\\\"\" | trimSuffix \"\\\"\") | replaceAll \"@@NORCA_TASK_DIR@@\" (env \"NORCA_TASK_DIR\" | toJSON | trimPrefix \"\\\"\" | trimSuffix \"\\\"\") }}{{ end }}", "noop"]
      "local/envoy/xds/lds.json" = ["{{ with nomadVar \"nomad/jobs/region-link/outbound\" }}{{ (index . \"listeners\").Value | replaceAll \"@@NORCA_SECRETS_DIR@@\" (env \"NORCA_SECRETS_DIR\" | toJSON | trimPrefix \"\\\"\" | trimSuffix \"\\\"\") | replaceAll \"@@NORCA_TASK_DIR@@\" (env \"NORCA_TASK_DIR\" | toJSON | trimPrefix \"\\\"\" | trimSuffix \"\\\"\") }}{{ end }}", "noop"]
    }
    error_message = "the outbound task writes its LDS and CDS files from its own Variable"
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

# NORCA_TASK_DIR is the local directory of the task: every file the link
# table names through the token is a template of the task of its group.
test "Envoy reads the files where the task writes them" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us", "ap"] }]
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "jp", service = "db", addresses = ["192.0.2.20:8443"] },
    ]
  }

  assert {
    condition = alltrue(flatten([
      for g, t in output.link_tables : [
        for p in regexall("@@NORCA_TASK_DIR@@/([a-z0-9/._-]+)", jsonencode(t)) :
        contains([for f in resource.job["region-link"].group[g].task.link.template : f.destination], "local/${p[0]}")
      ]
    ]))
    error_message = "each file the LDS and CDS files name is written by the task of their group"
  }

  assert {
    condition = alltrue(flatten([
      for g in ["inbound", "outbound"] : [
        for k, c in output["${g}_envoy_config"].dynamic_resources :
        contains([for f in resource.job["region-link"].group[g].task.link.template : f.destination], "local/${trimprefix(c.path_config_source.path, "${runtime_env("NORCA_TASK_DIR")}/")}")
      ]
    ]))
    error_message = "the LDS and CDS files the bootstrap names are written by the task"
  }

  assert {
    condition = (
      length(regexall("@@NORCA_TASK_DIR@@", jsonencode(output.link_tables))) > 0 &&
      length(regexall("@@NORCA_SECRETS_DIR@@/mtls/rbac.json", jsonencode(output.link_tables.outbound))) > 0 &&
      length(regexall(runtime_env("NORCA_TASK_DIR"), jsonencode([resource.variable]))) == 0 &&
      length(regexall(runtime_env("NORCA_SECRETS_DIR"), jsonencode([resource.variable]))) == 0
    )
    error_message = "the Variables name the task's directories by the tokens only: they hold no runtime value"
  }
}

# Both groups come from one group block: the task, its files and the
# metrics are the same code for both directions.

test "the groups differ only in their data" {
  values = {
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
      ["region-link:inbound", "${runtime_env("NORCA_TASK_DIR")}/envoy/inbound.json", ["local/envoy/inbound.json", "local/envoy/sds-link-cert.json", "local/envoy/sds-link-bundle.json", "local/envoy/xds/cds.json", "local/envoy/xds/lds.json"]],
      ["region-link:outbound", "${runtime_env("NORCA_TASK_DIR")}/envoy/outbound.json", ["local/envoy/outbound.json", "local/envoy/sds-link-cert.json", "local/envoy/sds-link-bundle.json", "local/envoy/sds-cert.json", "local/envoy/sds-bundle.json", "local/envoy/xds/cds.json", "local/envoy/xds/lds.json"]],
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
    exports = []
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443", "192.0.2.11:8443"] },
      { peer = "us", service = "kv", addresses = ["192.0.2.10:8443"] },
      { peer = "ap", service = "db", addresses = ["192.0.2.20:8443", "192.0.2.21:8443", "192.0.2.22:8443", "192.0.2.23:8443"] },
    ]
  }

  assert {
    condition = [
      for c in output.link_tables.outbound.clusters.resources : c.common_lb_config
    ] == [for i in range(3) : { healthy_panic_threshold = { value = 0 } }]
    error_message = "no panic mode: with every gateway failing the check, no link goes to any of them"
  }

  assert {
    condition = [
      for fc in output.link_tables.outbound.listeners.resources[0].filter_chains : fc.filters[1].typed_config.max_connect_attempts
    ] == [3, 3, 3]
    error_message = "a link has three attempts, whatever the number of gateways"
  }
}

test "an idle link is closed after an hour on both sides" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }, { name = "kv", service = "redis", peers = ["us"] }]
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = [
      for fc in output.link_tables.inbound.listeners.resources[0].filter_chains : fc.filters[0].typed_config.idle_timeout
    ] == ["3600s", "3600s"]
    error_message = "every chain of the inbound Envoy closes a link idle for 3600s"
  }

  assert {
    condition = [
      for fc in output.link_tables.outbound.listeners.resources[0].filter_chains : fc.filters[1].typed_config.idle_timeout
    ] == ["3600s"]
    error_message = "every import chain of the outbound Envoy closes a link idle for 3600s"
  }
}

# Metrics: the admin interface on 127.0.0.1, a listener for
# GET /stats/prometheus only, a <service>-metrics service per group.

test "no metrics by default" {
  values = {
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
      output.inbound_envoy_config.static_resources == { listeners = [], clusters = [] } &&
      output.outbound_envoy_config.static_resources == { listeners = [], clusters = [] } &&
      [for l in output.link_tables.inbound.listeners.resources : l.name] == ["link"] &&
      [for l in output.link_tables.outbound.listeners.resources : l.name] == ["imports"] &&
      [for c in output.link_tables.inbound.clusters.resources : c.name] == ["export_db"] &&
      [for c in output.link_tables.outbound.clusters.resources : c.name] == ["import_us_db"]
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
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      keys(resource.job["region-link"].group.inbound.network.port) == ["link", "metrics"] &&
      keys(resource.job["region-link"].group.outbound.network.port) == ["imports", "metrics"]
    )
    error_message = "each group has the port metrics, the inbound group also the link port, the outbound group also the port imports; the admin interface is not a port of the group"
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
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports         = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      [for l in output.inbound_envoy_config.static_resources.listeners : l.name] == ["norca_metrics"] &&
      [for l in output.outbound_envoy_config.static_resources.listeners : l.name] == ["norca_metrics"] &&
      [for l in output.link_tables.inbound.listeners.resources : l.name] == ["link"] &&
      [for l in output.link_tables.outbound.listeners.resources : l.name] == ["imports"]
    )
    error_message = "each Envoy has the listener norca_metrics in its bootstrap, fixed by the settings, and its links in the link table"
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
      keys(resource.job["region-link"].group.outbound.network.port) == ["imports", "metrics"] &&
      resource.job["region-link"].group.outbound.network.port.imports.static == null
    )
    error_message = "the inbound metrics listener is on metrics_port, the outbound one on metrics_port + 1; no other static port"
  }
}

test "static metrics ports above the dynamic port range fit" {
  values = {
    metrics_enabled = true
    metrics_port    = 32001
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
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "metrics_port and metrics_port + 1 (the outbound group's) are in 20000-32000"
}

test "a metrics port among the local ports is refused" {
  values = {
    metrics_enabled = true
    metrics_port    = 18999
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "metrics_port or metrics_port + 1 is one of the local ports"
}

test "a metrics port on the link port is refused" {
  values = {
    metrics_enabled = true
    metrics_port    = 8442
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "metrics_port or metrics_port + 1 is the link port"
}

test "a metrics port is free without metrics" {
  values = {
    metrics_port = 20000
    exports      = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition     = keys(resource.job["region-link"].group.inbound.network.port) == ["link"]
    error_message = "metrics_port is not checked and not used without metrics_enabled"
  }
}

test "a metrics service that is an import is refused" {
  values = {
    exports         = []
    metrics_enabled = true
    imports         = [{ peer = "us", service = "db", local_name = "region-link-out-metrics", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "the local names of the imports are different services"
}

test "a metrics service name past 63 characters is refused" {
  values = {
    metrics_enabled = true
    service_name    = "a${join("", [for n in range(55) : "b"])}"
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "service_name and outbound_service have at most 55 characters"
}

# The link table is a Variable per direction, not a part of the job: a link
# change rewrites the Variable only, and the job and its allocations stay.

test "the Variables are at the paths of the groups" {
  namespace = "links"

  values = {
    job_name = "rl"
    exports  = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports  = [{ peer = "us", service = "kv", addresses = ["192.0.2.20:8443"] }]
  }

  assert {
    condition = (
      resource.variable["links"]["inbound"].path == "nomad/jobs/rl/inbound" &&
      resource.variable["links"]["outbound"].path == "nomad/jobs/rl/outbound" &&
      output.link_variables == { inbound = "nomad/jobs/rl/inbound", outbound = "nomad/jobs/rl/outbound" }
    )
    error_message = "each direction's Variable is at nomad/jobs/<job>/<group>, which the tasks of the group read by their workload identity"
  }

  assert {
    condition = alltrue(flatten([
      for g in ["inbound", "outbound"] : [
        for t in resource.job["region-link"].group[g].task.link.template :
        trimprefix(t.data, "{{ with nomadVar \"nomad/jobs/rl/${g}\" }}") != t.data if can(regex("/xds/", t.destination))
      ]
    ]))
    error_message = "each group's task reads the Variable of its own group"
  }

  assert {
    condition     = !issensitive(resource.variable["links"]["inbound"].items.listeners)
    error_message = "the link table is public, not secret items"
  }
}

test "a direction without links has no Variable" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition     = keys(resource.variable["links"]) == ["inbound"]
    error_message = "only the inbound direction has a Variable"
  }
}

test "a link port in the dynamic port range on a host network is refused" {
  values = {
    port         = 20443
    host_network = "public"
    exports      = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "with host_network, port is in 20000-32000"
}

test "a link port in the dynamic port range on the default network fits" {
  values = {
    port    = 20443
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
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "metrics_port and metrics_port + 1 (the outbound group's) are in 20000-32000"
}

test "the admin interface follows local_port_base" {
  values = {
    metrics_enabled = true
    local_port_base = 12000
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
      [resource.job["region-link"].group.outbound.network.port.imports.to],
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
    exports         = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "metrics_port or metrics_port + 1 is one of the local ports"
}

test "a link port on the admin port is refused" {
  values = {
    port    = 19091
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "port is one of the local ports"
}

test "an import of IP addresses has three attempts, whatever their number" {
  values = {
    exports = []
    imports = [
      { peer = "us", service = "a", addresses = ["192.0.2.10:8443"] },
      { peer = "us", service = "b", addresses = ["192.0.2.10:8443", "192.0.2.11:8443"] },
      { peer = "us", service = "c", addresses = ["192.0.2.10:8443", "192.0.2.11:8443", "192.0.2.12:8443", "192.0.2.13:8443"] },
    ]
  }

  assert {
    condition = [
      for fc in output.link_tables.outbound.listeners.resources[0].filter_chains : fc.filters[1].typed_config.max_connect_attempts
    ] == [3, 3, 3]
    error_message = "three attempts for one, two and four gateway addresses"
  }
}

# A test renders once, so the two imports below stand for two renders of
# one import: they differ in their addresses (and in the names that come
# from the service). With the names of a swapped for those of b, a's filter
# chain must be b's: the addresses reach the cluster only. A changed chain
# is drained, cutting the import's established links; a changed cluster
# keeps them.
test "the gateway addresses of an import change its cluster, not its filter chain" {
  values = {
    exports = []
    imports = [
      { peer = "us", service = "a", addresses = ["192.0.2.10:8443"] },
      { peer = "us", service = "b", addresses = ["192.0.2.10:8443", "192.0.2.11:8443", "192.0.2.12:8443"] },
    ]
  }

  assert {
    condition     = replace(replace(jsonencode(output.link_tables.outbound.listeners.resources[0].filter_chains[0]), "us-a", "us-b"), "us_a", "us_b") == jsonencode(output.link_tables.outbound.listeners.resources[0].filter_chains[1])
    error_message = "the filter chain of an import depends on its addresses"
  }

  assert {
    condition     = replace(replace(jsonencode(merge(output.link_tables.outbound.clusters.resources[0], { load_assignment = null })), "us_a", "us_b"), "\"sni\":\"a.", "\"sni\":\"b.") == jsonencode(merge(output.link_tables.outbound.clusters.resources[1], { load_assignment = null }))
    error_message = "apart from its endpoints, the cluster of an import depends on its addresses"
  }

  assert {
    condition = [
      for c in output.link_tables.outbound.clusters.resources : length(c.load_assignment.endpoints[0].lb_endpoints)
    ] == [1, 3]
    error_message = "the cluster of an import does not follow its addresses: one endpoint per address"
  }
}

test "an import with a DNS name tries three times" {
  values = {
    exports = []
    imports = [
      { peer = "us", service = "a", addresses = ["gw.us.example:8443"] },
      { peer = "us", service = "b", addresses = ["192.0.2.10:8443", "gw.us.example:8443"] },
      { peer = "us", service = "c", addresses = ["10.0.0.1.example:8443"] },
    ]
  }

  assert {
    condition = [
      for fc in output.link_tables.outbound.listeners.resources[0].filter_chains : fc.filters[1].typed_config.max_connect_attempts
    ] == [3, 3, 3]
    error_message = "a DNS name may resolve to several gateways: three attempts"
  }
}

# 0.2.0: the peers trust the region link CA, the link table is in the
# Variables nomad/jobs/<job>/<group>, and the job holds only what the
# module's settings fix.

test "no ca_bundle anywhere" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports = [{ peer = "us", service = "kv", addresses = ["192.0.2.20:8443"] }]
  }

  assert {
    condition     = keys(resource.variable) == ["links"]
    error_message = "the Variables of the release are the link tables only: no Variable of peer CA bundles"
  }

  assert {
    condition = alltrue(flatten([
      for g in values(resource.job["region-link"].group) : [
        for t in g.task.link.template : !can(regex("peers/|peer-ca", t.destination))
      ]
    ]))
    error_message = "no task writes a per-peer CA file or SDS file"
  }

  assert {
    condition     = length(regexall("ca_bundle|peer-ca|BEGIN CERTIFICATE", jsonencode([resource.job["region-link"], resource.variable]))) == 0
    error_message = "neither the job nor a Variable names a peer CA"
  }
}

test "ca_bundle is refused" {
  values = {
    peers   = { us = { ca_bundle = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "ca_bundle is gone in 0.2.0: links trust the region link CA"
}

test "peers default from the links" {
  region = "ap"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["eu"] }]
    imports = [{ peer = "us", service = "kv", addresses = ["192.0.2.20:8443"] }]
  }

  assert {
    condition     = output.peer_spiffe_outbound["eu"] == "spiffe://eu.link/ns/default/job/region-link/group/outbound"
    error_message = "the peer of an export is admitted by the link identity of its default outbound group"
  }

  assert {
    condition     = output.peer_spiffe_inbound["us"] == "spiffe://us.link/ns/default/job/region-link/group/inbound"
    error_message = "the peer of an import is verified by the link identity of its default inbound group"
  }

  assert {
    condition     = keys(output.peer_spiffe_inbound) == ["eu", "us"] && keys(output.peer_spiffe_outbound) == ["eu", "us"]
    error_message = "the peer regions are those the exports and imports name"
  }
}

test "an own region name with a dot is refused" {
  region = "eu.west"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  expect_error = "is not one DNS label of letters, digits and -"
}

test "an own region name with an underscore is refused" {
  region = "us_east"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["eu"] }]
  }

  expect_error = "is not one DNS label of letters, digits and -"
}

test "a peer region name with a dot is refused" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = ["eu.west"] }]
  }

  expect_error = "is not one DNS label of letters, digits and -"
}

test "a peer region name with an underscore is refused" {
  values = {
    exports = []
    imports = [{ peer = "us_east", service = "db", local_name = "us-east-db", addresses = ["192.0.2.10:8443"] }]
  }

  expect_error = "is not one DNS label of letters, digits and -"
}

# The job is the same with one peer of an export and with two: a peer added
# changes the Variable nomad/jobs/<job>/inbound only. A test sees one
# render, so both tests check the job against the same length and find no
# text of the link table in it; the Variables differ. The length literals of
# these and of the job tests further down were measured on the test render:
# when the job changes, measure them again.

test "the link table is in the Variable" {
  region = "eu"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition = (
      resource.variable["links"]["inbound"].path == "nomad/jobs/region-link/inbound" &&
      keys(resource.variable["links"]["inbound"].items) == ["clusters", "listeners"]
    )
    error_message = "the inbound link table is the Variable nomad/jobs/<job>/inbound, with the items listeners and clusters"
  }

  assert {
    condition = [
      for fc in jsondecode(resource.variable["links"]["inbound"].items.listeners).resources[0].filter_chains : fc.filter_chain_match.server_names
    ] == [["db.us.eu.link"]]
    error_message = "the Variable holds the chain of the peer"
  }

  assert {
    condition     = strlen(jsonencode(resource.job["region-link"])) == 4670
    error_message = "the job has the length of the job with two peers (the test below)"
  }

  assert {
    condition     = length(regexall("spiffe://|db\\.us\\.eu\\.link", jsonencode(resource.job["region-link"]))) == 0
    error_message = "the job holds no SNI name and no SPIFFE ID of a peer"
  }
}

test "a peer added to an export changes only the Variable" {
  region = "eu"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us", "ap"] }]
  }

  assert {
    condition = [
      for fc in jsondecode(resource.variable["links"]["inbound"].items.listeners).resources[0].filter_chains : fc.filter_chain_match.server_names
    ] == [["db.us.eu.link"], ["db.ap.eu.link"]]
    error_message = "the Variable holds a chain per peer"
  }

  assert {
    condition     = strlen(jsonencode(resource.job["region-link"])) == 4670
    error_message = "the job has the length of the job with one peer (the test above)"
  }

  assert {
    condition     = length(regexall("spiffe://|db\\.(us|ap)\\.eu\\.link", jsonencode(resource.job["region-link"]))) == 0
    error_message = "the job holds no SNI name and no SPIFFE ID of a peer"
  }
}

test "a pinned export port is used" {
  values = {
    exports = [
      { name = "a", service = "sa", peers = ["us"] },
      { name = "b", service = "sb", peers = ["us"], local_port = 19050 },
      { name = "c", service = "sc", peers = ["us"] },
    ]
  }

  assert {
    condition     = [for c in output.export_chains : c.upstream_port] == [19001, 19050, 19003]
    error_message = "a pinned local_port is used, the others stay local_port_base + 1 + their index"
  }

  assert {
    condition     = [for u in values(resource.job["region-link"].group.inbound.service[1].mtls.upstream) : u.local_port] == [19001, 19050, 19003]
    error_message = "the sidecar upstreams listen on the same ports"
  }
}

test "removing a middle export with pinned ports moves nothing" {
  # Before: a, b, c on 19001, 19002, 19003, with c pinned to 19003. After b
  # is removed, c keeps its port and its upstream.
  values = {
    exports = [
      { name = "a", service = "sa", peers = ["us"] },
      { name = "c", service = "sc", peers = ["us"], local_port = 19003 },
    ]
  }

  assert {
    condition = (
      [for c in output.export_chains : c.upstream_port] == [19001, 19003] &&
      resource.job["region-link"].group.inbound.service[1].mtls.upstream["export-c"].local_port == 19003
    )
    error_message = "c keeps its port: its sidecar listener is not replaced"
  }

  assert {
    condition = [
      for c in jsondecode(resource.variable["links"]["inbound"].items.clusters).resources :
      [c.name, c.load_assignment.endpoints[0].lb_endpoints[0].endpoint.address.socket_address.port_value]
    ] == [["export_a", 19001], ["export_c", 19003]]
    error_message = "the cluster of an export goes to its port"
  }
}

test "a pinned export port outside the export ports is refused" {
  values = {
    exports = [{ name = "a", service = "sa", peers = ["us"], local_port = 19090 }]
  }

  expect_error = "exports[].local_port is outside local_port_base + 1 to local_port_base + 89"
}

test "two exports on one port are refused" {
  values = {
    exports = [
      { name = "a", service = "sa", peers = ["us"] },
      { name = "b", service = "sb", peers = ["us"], local_port = 19001 },
    ]
  }

  expect_error = "two exports have the same local port"
}

test "a link table past 64 KiB is refused" {
  values = {
    exports = [for n in range(60) : { name = "export-${n}", service = "service-${n}", peers = ["us"] }]
  }

  expect_error = "more than the 64 KiB a Variable holds"
}

test "40 export chains fit" {
  values = {
    exports = [for n in range(40) : { name = "export-${n}", service = "service-${n}", peers = ["us"] }]
  }

  assert {
    condition     = length(output.export_chains) == 40
    error_message = "40 export chains fit in the Variable"
  }
}

test "the job runs on clients with link certificates" {
  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  # The constraint block, written once, reads as an object.
  assert {
    condition = (
      resource.job["region-link"].constraint.attribute == runtime("attr.norca.mtls.link") &&
      resource.job["region-link"].constraint.operator == "is_set"
    )
    error_message = "the job constrains attr.norca.mtls.link is_set"
  }
}

test "the link attribute constraint stays next to placement constraints" {
  values = {
    constraints = [{ attribute = "$${meta.gateway}", value = "true" }]
    exports     = [{ name = "db", service = "postgres", peers = ["us"] }]
  }

  assert {
    condition = [for c in resource.job["region-link"].constraint : [c.attribute, c.operator]] == [
      [runtime("attr.norca.mtls.link"), "is_set"],
      ["$${meta.gateway}", "="],
    ]
    error_message = "the job constrains attr.norca.mtls.link is_set, then the placement constraints"
  }
}

# 0.2.0, the imports: each import is an app-mode service of the outbound
# group on its one port imports. The outbound link Envoy takes the mesh
# clients' mTLS itself, with one filter chain per import chosen by the SNI
# name the clients' sidecars send, and the intentions of the region come from
# the client's RBAC file (envoy_rbac). Adding an import adds a service and a
# chain: no sidecar changes, so the job update is in place.

test "imports are app-mode services" {
  region    = "eu"
  namespace = "links"

  values = {
    exports = []
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "AP", service = "kv", local_name = "kv-asia", addresses = ["192.0.2.20:8443"] },
    ]
  }

  assert {
    condition = [
      for s in resource.job["region-link"].group.outbound.service : [s.name, s.port, s.provider, s.mtls.mode, try(s.mtls.envoy_rbac, null) == true, try(s.mtls.link, null) == true]
      ] == [
      ["region-link-out", "19090", "nomad", "app", false, true],
      ["us-db", "imports", "nomad", "app", true, false],
      ["kv-asia", "imports", "nomad", "app", true, false],
    ]
    error_message = "outbound_service holds the link certificate; each import is an app-mode service with envoy_rbac on the port imports, by its local name"
  }

  assert {
    condition     = [for s in resource.job["region-link"].group.outbound.service : s.name if try(s.mtls.mode, "") == "sidecar"] == []
    error_message = "the outbound group has no sidecar-mode service: no Envoy is injected for an import"
  }

  assert {
    condition     = [for r in output.import_routes : r.mtls_name] == ["us-db.service.links.eu.norca", "kv-asia.service.links.eu.norca"]
    error_message = "the mTLS name of an import is the regional name of its local service, the SNI its consumers send"
  }
}

test "one published imports port" {
  values = {
    exports = []
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "us", service = "kv", addresses = ["192.0.2.10:8443"] },
    ]
  }

  assert {
    condition = resource.job["region-link"].group.outbound.network.port == {
      imports = { static = null, to = 19100, host_network = null }
    }
    error_message = "the outbound group has one port, imports: dynamic on the node, local_port_base + 100 in the group's network namespace"
  }

  assert {
    condition     = [for s in resource.job["region-link"].group.outbound.service : s.port if s.name != "region-link-out"] == ["imports", "imports"]
    error_message = "every import is a service on the port imports: no port per import"
  }

  assert {
    condition = [
      for l in output.link_tables.outbound.listeners.resources : [l.name, l.address.socket_address]
    ] == [["imports", { address = "0.0.0.0", port_value = 19100 }]]
    error_message = "the outbound link Envoy has one listener, on the port imports maps to"
  }
}

# A test sees one render: the job with one import and the job with a second
# import are compared by their length (re-measure it when the job changes),
# and the sidecar-mode services are the same in both.
test "one import, the job" {
  region = "eu"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = strlen(jsonencode(resource.job["region-link"])) == 10278
    error_message = "the job with one import has this length (the test below adds an import)"
  }

  assert {
    condition = flatten([
      for g in values(resource.job["region-link"].group) : [for s in g.service : [s.name, jsonencode(s.mtls)] if try(s.mtls.mode, "") == "sidecar"]
      ]) == [
      "region-link-in", jsonencode(resource.job["region-link"].group.inbound.service[1].mtls),
    ]
    error_message = "the only sidecar-mode service is the inbound mesh service"
  }

  assert {
    condition     = strlen(jsonencode(resource.job["region-link"].group.inbound.service[1].mtls)) == 137
    error_message = "the sidecar's mtls block has this length (the test below adds an import)"
  }
}

test "adding an import is not a sidecar change" {
  region = "eu"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443"] },
      { peer = "us", service = "kv", addresses = ["192.0.2.10:8443"] },
    ]
  }

  assert {
    condition = (
      strlen(jsonencode(resource.job["region-link"])) ==
      10278 + 1 + strlen(jsonencode(resource.job["region-link"].group.outbound.service[2]))
    )
    error_message = "the job is the job with one import (the test above) and one more service"
  }

  assert {
    condition = (
      resource.job["region-link"].group.outbound.service[2].name == "us-kv" &&
      resource.job["region-link"].group.outbound.service[2].mtls.mode == "app"
    )
    error_message = "the added service is the import's, in app mode"
  }

  assert {
    condition = (
      [for g in values(resource.job["region-link"].group) : [for s in g.service : s.name if try(s.mtls.mode, "") == "sidecar"]] == [["region-link-in"], []] &&
      strlen(jsonencode(resource.job["region-link"].group.inbound.service[1].mtls)) == 137
    )
    error_message = "the sidecar-mode services are those of the job with one import, unchanged"
  }
}

test "one chain per import" {
  region = "eu"

  values = {
    exports = []
    imports = [
      { peer = "us", service = "db", addresses = ["192.0.2.10:8443", "192.0.2.11:8443"] },
      { peer = "ap", service = "kv", local_name = "kv-asia", addresses = ["gw.ap.example:8443"] },
    ]
  }

  assert {
    condition = [
      for fc in output.link_tables.outbound.listeners.resources[0].filter_chains : [fc.name, fc.filter_chain_match]
      ] == [
      ["us-db", { server_names = ["us-db.service.default.eu.norca"] }],
      ["kv-asia", { server_names = ["kv-asia.service.default.eu.norca"] }],
    ]
    error_message = "one chain per import, chosen by the mTLS name of its local service"
  }

  assert {
    condition = alltrue([
      for fc in output.link_tables.outbound.listeners.resources[0].filter_chains : fc.filters[0] == {
        name = "norca-intentions"
        config_discovery = {
          config_source = {
            path_config_source = {
              path              = "@@NORCA_SECRETS_DIR@@/mtls/rbac.json"
              watched_directory = { path = "@@NORCA_SECRETS_DIR@@/mtls" }
            }
          }
          type_urls = ["type.googleapis.com/envoy.extensions.filters.network.rbac.v3.RBAC"]
        }
      }
    ])
    error_message = "the first filter of each chain is the RBAC filter of the intentions, from the client's file rbac.json"
  }

  assert {
    condition = [
      for fc in output.link_tables.outbound.listeners.resources[0].filter_chains : [
        length(fc.filters), fc.filters[1].name, fc.filters[1].typed_config.cluster, fc.filters[1].typed_config.stat_prefix,
      ]
      ] == [
      [2, "envoy.filters.network.tcp_proxy", "import_us_db", "import_us_db"],
      [2, "envoy.filters.network.tcp_proxy", "import_ap_kv", "import_ap_kv"],
    ]
    error_message = "then a TCP proxy to the import's cluster"
  }

  assert {
    condition = alltrue([
      for fc in output.link_tables.outbound.listeners.resources[0].filter_chains : fc.transport_socket == {
        name = "envoy.transport_sockets.tls"
        typed_config = {
          "@type"                    = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.DownstreamTlsContext"
          require_client_certificate = true
          common_tls_context = {
            tls_certificate_sds_secret_configs = [{
              name       = "workload"
              sds_config = { path_config_source = { path = "@@NORCA_TASK_DIR@@/envoy/sds-cert.json" }, resource_api_version = "V3" }
            }]
            validation_context_sds_secret_config = {
              name       = "workload-bundle"
              sds_config = { path_config_source = { path = "@@NORCA_TASK_DIR@@/envoy/sds-bundle.json" }, resource_api_version = "V3" }
            }
          }
        }
      }
    ])
    error_message = "each chain serves the workload certificate and requires a client certificate of the region's workload CA"
  }

  assert {
    condition = (
      output.envoy_cert_secret.resources == [{
        "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.Secret"
        name    = "workload"
        tls_certificate = {
          certificate_chain = { filename = "${runtime_env("NORCA_SECRETS_DIR")}/mtls/cert.pem" }
          private_key       = { filename = "${runtime_env("NORCA_SECRETS_DIR")}/mtls/key.pem" }
          watched_directory = { path = "${runtime_env("NORCA_SECRETS_DIR")}/mtls" }
        }
      }] &&
      output.envoy_bundle_secret.resources == [{
        "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.Secret"
        name    = "workload-bundle"
        validation_context = {
          trusted_ca        = { filename = "${runtime_env("NORCA_SECRETS_DIR")}/mtls/bundle.pem" }
          watched_directory = { path = "${runtime_env("NORCA_SECRETS_DIR")}/mtls" }
        }
      }]
    )
    error_message = "the workload certificate, its key and the region's bundle are the files of the mtls hook, read again when their directory changes"
  }

  assert {
    condition = {
      for t in resource.job["region-link"].group.outbound.task.link.template : t.destination => t.data if can(regex("sds-(cert|bundle)", t.destination))
      } == {
      "local/envoy/sds-cert.json"   = jsonencode(output.envoy_cert_secret)
      "local/envoy/sds-bundle.json" = jsonencode(output.envoy_bundle_secret)
    }
    error_message = "the outbound task writes the SDS files of the workload certificate and bundle"
  }

  assert {
    condition = (
      keys(output.link_tables.outbound.listeners.resources[0]) == ["@type", "address", "filter_chains", "listener_filters", "name"] &&
      output.link_tables.outbound.listeners.resources[0].listener_filters == [{
        name         = "envoy.filters.listener.tls_inspector"
        typed_config = { "@type" = "type.googleapis.com/envoy.extensions.filters.listener.tls_inspector.v3.TlsInspector" }
      }]
    )
    error_message = "the imports listener has its name, address and TLS inspector, then the chains: nothing at the listener level depends on the imports"
  }
}

test "peer clusters use the link certificate" {
  region = "eu"

  values = {
    exports = []
    peers   = { us = { inbound_group = "gw" } }
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = output.link_tables.outbound.clusters.resources[0].transport_socket.typed_config == {
      "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.UpstreamTlsContext"
      sni     = "db.eu.us.link"
      common_tls_context = {
        tls_certificate_sds_secret_configs = [{
          name       = "link"
          sds_config = { path_config_source = { path = "@@NORCA_TASK_DIR@@/envoy/sds-link-cert.json" }, resource_api_version = "V3" }
        }]
        combined_validation_context = {
          default_validation_context = {
            match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = "spiffe://us.link/ns/default/job/region-link/group/gw" } }]
          }
          validation_context_sds_secret_config = {
            name       = "link-bundle"
            sds_config = { path_config_source = { path = "@@NORCA_TASK_DIR@@/envoy/sds-link-bundle.json" }, resource_api_version = "V3" }
          }
        }
      }
    }
    error_message = "an import's cluster presents the link certificate with the export's SNI name and admits only the peer's inbound link SPIFFE ID, under the link bundle"
  }
}

# The job is the same with other gateway addresses of an import and with a
# peers override: both change the Variable nomad/jobs/<job>/outbound only.
# A test sees one render, so the three tests check the job against the same
# length (re-measure it when the job changes) and find no address, SNI name
# or SPIFFE ID in it.

test "an import's addresses are in the Variable only" {
  region = "eu"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition     = strlen(jsonencode(resource.job["region-link"])) == 10278
    error_message = "the job has the length of the jobs of the two tests below"
  }

  assert {
    condition     = length(regexall("spiffe://|192\\.0\\.2\\.|db\\.eu\\.us\\.link|db\\.us\\.eu\\.link", jsonencode(resource.job["region-link"]))) == 0
    error_message = "the job holds no gateway address, link SNI name or SPIFFE ID"
  }
}

test "other addresses of an import change only the Variable" {
  region = "eu"

  values = {
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports = [{ peer = "us", service = "db", addresses = ["gw-1.us.example.net:9443", "198.51.100.17:8443"] }]
  }

  assert {
    condition = [
      for e in jsondecode(resource.variable["links"]["outbound"].items.clusters).resources[0].load_assignment.endpoints[0].lb_endpoints : e.endpoint.address.socket_address
    ] == [{ address = "gw-1.us.example.net", port_value = 9443 }, { address = "198.51.100.17", port_value = 8443 }]
    error_message = "the Variable holds the new addresses"
  }

  assert {
    condition     = strlen(jsonencode(resource.job["region-link"])) == 10278
    error_message = "the job has the length of the job with the other addresses (the test above)"
  }

  assert {
    condition     = length(regexall("spiffe://|gw-1|198\\.51\\.100\\.|db\\.eu\\.us\\.link", jsonencode(resource.job["region-link"]))) == 0
    error_message = "the job holds no gateway address, link SNI name or SPIFFE ID"
  }
}

test "a peers override changes only the Variable" {
  region = "eu"

  values = {
    peers   = { us = { namespace = "links", job = "rl", inbound_group = "gw", outbound_group = "client" } }
    exports = [{ name = "db", service = "postgres", peers = ["us"] }]
    imports = [{ peer = "us", service = "db", addresses = ["192.0.2.10:8443"] }]
  }

  assert {
    condition = (
      length(regexall("spiffe://us.link/ns/links/job/rl/group/gw", resource.variable["links"]["outbound"].items.clusters)) == 1 &&
      length(regexall("spiffe://us.link/ns/links/job/rl/group/client", resource.variable["links"]["inbound"].items.listeners)) == 1
    )
    error_message = "the Variables hold the peer's overridden identities"
  }

  assert {
    condition     = strlen(jsonencode(resource.job["region-link"])) == 10278
    error_message = "the job has the length of the job without the override (the tests above)"
  }

  assert {
    condition     = length(regexall("spiffe://|links/job|group/gw", jsonencode(resource.job["region-link"]))) == 0
    error_message = "the job holds no SPIFFE ID of a peer"
  }
}

test "20 imports fit" {
  region = "eu-west"

  values = {
    exports = []
    imports = [
      for n in range(20) : { peer = "us-east", service = "service-${n}", addresses = ["gw1.us-east.example.net:8443", "gw2.us-east.example.net:8443"] }
    ]
  }

  assert {
    condition     = length(output.link_tables.outbound.listeners.resources[0].filter_chains) == 20
    error_message = "20 imports fit in the Variable"
  }
}

test "25 imports are past 64 KiB" {
  region = "eu-west"

  values = {
    exports = []
    imports = [
      for n in range(25) : { peer = "us-east", service = "service-${n}", addresses = ["gw1.us-east.example.net:8443", "gw2.us-east.example.net:8443"] }
    ]
  }

  expect_error = "about 50 export x peer chains, or 18 to 20 imports, fit in one release. To split the links, pair a second release here with a matching second release in each peer"
}

test "a moved export without a free port is refused with a way out" {
  values = {
    exports = [
      { name = "a", service = "sa", peers = ["us"] },
      { name = "c", service = "sc", peers = ["us"], local_port = 19003 },
      { name = "d", service = "sd", peers = ["us"] },
    ]
  }

  expect_error = "give the new or moved export a free local_port"
}
