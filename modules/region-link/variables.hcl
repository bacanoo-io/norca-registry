# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# ---------------------------------------------------------------------------
# Job and placement
# ---------------------------------------------------------------------------

variable "job_name" {
  description = "Name of the job, which runs in the namespace of the release. The peers name both in their values (peers.<region>.job and .namespace): the SPIFFE IDs of the two groups carry them."
  type        = string
  default     = "region-link"

  ui {
    tab   = "general"
    group = "Job"
  }

  validation {
    pattern = "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,52}$"
  }
}

variable "datacenters" {
  description = "Datacenters of the job."
  type        = list(string)
  default     = ["*"]

  ui {
    tab   = "general"
    group = "Placement"
  }

  validation {
    min_items = 1
    item {
      min_length = 1
    }
  }
}

variable "node_pool" {
  description = "Node pool of the job, e.g. the pool of the gateway nodes that the peer regions reach. Empty uses the default node pool."
  type        = string
  default     = ""

  ui {
    tab    = "general"
    group  = "Placement"
    widget = "node-pool-select"
  }
}

variable "constraints" {
  description = "Extra placement constraints, e.g. {attribute = \"$${meta.gateway}\", operator = \"=\", value = \"true\"}."
  type = list(object({
    attribute = string
    operator  = optional(string, "=")
    value     = optional(string, "")
  }))
  default = []

  ui {
    tab   = "general"
    group = "Placement"
  }

  validation {
    item {
      attribute "operator" {
        one_of = ["=", "!=", ">", ">=", "<", "<=", "regexp", "set_contains", "set_contains_any", "is_set", "is_not_set", "version", "semver"]
      }
    }
  }
}

variable "inbound_count" {
  description = "Instances of the inbound group (the exports), each with the link port on its node."
  type        = number
  default     = 1

  ui {
    tab   = "general"
    group = "Placement"
  }

  validation {
    min     = 1
    integer = true
  }
}

variable "outbound_count" {
  description = "Instances of the outbound group (the imports)."
  type        = number
  default     = 1

  ui {
    tab   = "general"
    group = "Placement"
  }

  validation {
    min     = 1
    integer = true
  }
}

variable "distinct_hosts" {
  description = "Place the instances of a group on different nodes. The inbound instances publish the same static link port, so two of them never share a node: with inbound_count above 1 (or a static metrics_port and a count above 1) it stays true."
  type        = bool
  default     = true

  ui {
    tab   = "general"
    group = "Placement"
  }
}

# ---------------------------------------------------------------------------
# Ports and services
# ---------------------------------------------------------------------------

variable "port" {
  description = "The link port: the static port of the inbound group on its nodes, which the peer regions connect to (their imports' addresses) over IPv4. The only port of the module that the peer regions reach; the injected sidecars publish a dynamic port each, mesh mTLS only."
  type        = number
  default     = 8443

  ui {
    tab   = "general"
    group = "Network"
  }

  validation {
    min     = 1
    max     = 65535
    integer = true
  }
}

variable "host_network" {
  description = "Client host network the link port is bound to, e.g. the interface the peer regions reach. Empty: the default network of the node."
  type        = string
  default     = ""

  ui {
    tab   = "general"
    group = "Network"
  }
}

variable "local_port_base" {
  description = "First of the local ports inside the groups' network namespaces, never published on the node: the inbound mesh service on local_port_base, the exports on local_port_base + 1 + their index, the outbound app service on local_port_base + 90, with metrics_enabled the Envoy admin interfaces on local_port_base + 91 (127.0.0.1), the imports on local_port_base + 100 + their index. The range stays out of the dynamic port range of the clients (min_dynamic_port to max_dynamic_port, 20000 to 32000 by default): the injected sidecars listen on a dynamic port in the same network namespace."
  type        = number
  default     = 19000

  ui {
    tab   = "general"
    group = "Network"
  }

  validation {
    min     = 1024
    max     = 65000
    integer = true
  }
}

variable "service_name" {
  description = "Service of the inbound link listener (mtls mode app). It is the source that the intentions of this region name to let the link reach an exported service: region-link -> postgres."
  type        = string
  default     = "region-link"

  ui {
    tab   = "general"
    group = "Services"
  }

  validation {
    pattern = "^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$"
  }
}

variable "inbound_mesh_service" {
  description = "Service of the inbound group in mtls mode sidecar, whose upstreams are the exported local services."
  type        = string
  default     = "region-link-in"

  ui {
    tab   = "general"
    group = "Services"
  }

  validation {
    pattern = "^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$"
  }
}

variable "outbound_service" {
  description = "Service of the outbound link Envoy (mtls mode app), which holds the client certificate the peers admit."
  type        = string
  default     = "region-link-out"

  ui {
    tab   = "general"
    group = "Services"
  }

  validation {
    pattern = "^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$"
  }
}

# ---------------------------------------------------------------------------
# Links: exports, imports and peers
# ---------------------------------------------------------------------------

variable "exports" {
  description = "Local services this region exports. name: the name the peers import it by (lower case letters, digits and -); service: the local service; namespace: its namespace, the job's when empty; peers: the regions that may reach it; local_port: the export's local port inside the inbound group, local_port_base + 1 + its index when not given. A port that moves replaces the export's sidecar listener: add exports at the end, and before removing one that is not the last, pin local_port on the ones after it."
  type = list(object({
    name       = string
    service    = string
    namespace  = optional(string, "")
    peers      = list(string)
    local_port = optional(number)
  }))
  # No default, [] for a region that only imports: a release links at least
  # one service (the rule links_given), and Rigger installs a module whose
  # every variable has a default with no values at all, which links nothing.

  ui {
    tab    = "links"
    group  = "Exports"
    widget = "object-list"
  }

  validation {
    unique_by = "name"
    item {
      attribute "name" {
        pattern = "^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$"
      }
      attribute "service" {
        pattern = "^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$"
      }
      attribute "namespace" {
        pattern = "^([a-zA-Z0-9-]{1,128})?$"
      }
      attribute "peers" {
        min_items = 1
        unique    = true
      }
      attribute "local_port" {
        integer = true
      }
    }
  }
}

variable "imports" {
  description = "Services of peer regions this region imports. peer: the peer region; service: the name the peer exports it by; local_name: the local service the mesh clients reach it through, <peer>-<service> with the peer in lower case when empty; addresses: the peer's link gateways, host:port each (the peer's link port), the host an IPv4 address or a DNS name with an A record: the links go over IPv4."
  type = list(object({
    peer       = string
    service    = string
    local_name = optional(string, "")
    addresses  = list(string)
  }))
  default = []

  ui {
    tab    = "links"
    group  = "Imports"
    widget = "object-list"
  }

  validation {
    item {
      attribute "service" {
        pattern = "^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$"
      }
      attribute "addresses" {
        min_items = 1
        item {
          # host:port with a port of 1-65535.
          pattern = "^(\\[[0-9A-Fa-f:.]+\\]|[A-Za-z0-9.-]+):([1-9][0-9]{0,3}|[1-5][0-9]{4}|6[0-4][0-9]{3}|65[0-4][0-9]{2}|655[0-2][0-9]|6553[0-5])$"
        }
      }
    }
  }
}

variable "peers" {
  description = "Overrides of a peer region's link identity, by region name, for a peer whose region-link release is not the default one: namespace, job, inbound_group, outbound_group, where the peer runs it (default, region-link, inbound, outbound). The peer regions themselves follow from exports and imports; a peer's link identity is spiffe://<lower-case region>.link/ns/<namespace>/job/<job>/group/<group>, under the region link CA that every linked region trusts. ca_bundle and trust_domain of 0.1.0 are refused."
  type = map(object({
    # Refused (rules no_ca_bundle, no_trust_domain): written here so that a
    # value of 0.1.0 is refused with a message, not dropped without one.
    ca_bundle      = optional(string)
    trust_domain   = optional(string)
    namespace      = optional(string, "default")
    job            = optional(string, "region-link")
    inbound_group  = optional(string, "inbound")
    outbound_group = optional(string, "outbound")
  }))
  default = {}

  ui {
    tab   = "links"
    group = "Peers"
  }

  # The key is a region name (the rule region_names says what it may be);
  # the other names are segments of the peer's SPIFFE IDs, which are never
  # "." or "..".
  validation {
    key_pattern = "^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$"
    item {
      attribute "namespace" {
        pattern = "^[a-zA-Z0-9-]{1,128}$"
      }
      attribute "job" {
        pattern = "^([A-Za-z0-9._-]*[A-Za-z0-9_-][A-Za-z0-9._-]*|\\.{3,})$"
      }
      attribute "inbound_group" {
        pattern = "^([A-Za-z0-9._-]*[A-Za-z0-9_-][A-Za-z0-9._-]*|\\.{3,})$"
      }
      attribute "outbound_group" {
        pattern = "^([A-Za-z0-9._-]*[A-Za-z0-9_-][A-Za-z0-9._-]*|\\.{3,})$"
      }
    }
  }
}

# ---------------------------------------------------------------------------
# Envoy
# ---------------------------------------------------------------------------

variable "envoy_driver" {
  description = "Driver of the link Envoy tasks: docker, podman, or exec (an Envoy binary on the nodes). The tasks run in the groups' network namespaces."
  type        = string
  default     = "docker"

  ui {
    tab   = "envoy"
    group = "Envoy"
  }

  validation {
    one_of = ["docker", "podman", "exec"]
  }
}

variable "envoy_image" {
  description = "Envoy image of the link tasks (docker, podman), e.g. docker.io/envoyproxy/envoy:v1.40.1. Empty uses the image of the node meta (norca.mtls.envoy_image)."
  type        = string
  default     = ""

  ui {
    tab   = "envoy"
    group = "Envoy"
  }
}

variable "envoy_binary" {
  description = "Path of the Envoy binary on the nodes (exec)."
  type        = string
  default     = ""

  ui {
    tab   = "envoy"
    group = "Envoy"
  }
}

variable "envoy_log_level" {
  description = "Envoy log level of the link tasks (trace, debug, info, warning, error, critical, off). Empty uses the node meta norca.mtls.envoy_log_level (default info)."
  type        = string
  default     = ""

  ui {
    tab   = "envoy"
    group = "Envoy"
  }

  validation {
    one_of = ["", "trace", "debug", "info", "warning", "warn", "error", "critical", "off"]
  }
}

variable "envoy_resources" {
  description = "Resources of each link Envoy task: cpu in MHz, memory in MB."
  type = object({
    cpu    = number
    memory = number
  })
  default = {
    cpu    = 200
    memory = 128
  }

  ui {
    tab   = "envoy"
    group = "Envoy"
  }
}

variable "metrics_enabled" {
  description = "Expose the Prometheus statistics of the link Envoys: GET /stats/prometheus only, on the port metrics of each group, registered with the tag metrics as the service <service_name>-metrics (inbound group) and <outbound_service>-metrics (outbound group). The admin interface of each Envoy listens on 127.0.0.1 and the local port local_port_base + 91 only, never published."
  type        = bool
  default     = false

  ui {
    tab   = "envoy"
    group = "Metrics"
  }
}

variable "metrics_port" {
  description = "Static port of the metrics listeners on the default network of the node: the inbound group's on metrics_port, the outbound group's on metrics_port + 1, outside the local ports and the clients' dynamic port range (20000 to 32000 by default). 0 (default): dynamic ports, which the collector finds through the catalog."
  type        = number
  default     = 0

  ui {
    tab   = "envoy"
    group = "Metrics"
  }

  validation {
    min     = 0
    max     = 65534
    integer = true
  }
}

# ---------------------------------------------------------------------------
# Rules: conditions across the variables, checked before rendering.
# ---------------------------------------------------------------------------

# Each direction is a group that exists only with links in it: without
# exports and imports the job would have no group, which Norca refuses.
rule "links_given" {
  condition     = length(var.exports) + length(var.imports) > 0
  error_message = "exports and imports are both empty: a release links at least one service, as an export or an import."
}

rule "no_ca_bundle" {
  condition     = alltrue([for p in values(var.peers) : p.ca_bundle == null])
  error_message = "ca_bundle is gone in 0.2.0: links trust the region link CA, which every linked region installs (the deployer's region_links, or norca mtls link-ca). Remove ca_bundle from peers."
}

rule "no_trust_domain" {
  condition     = alltrue([for p in values(var.peers) : p.trust_domain == null])
  error_message = "trust_domain is gone in 0.2.0: a peer's link identity is under <lower-case region>.link, the trust domain of the region link CA. Remove trust_domain from peers."
}

# A peer region is the link trust domain <lower-case region>.link and a part
# of the SNI names: one DNS label after lowering. A dot would put one
# region's trust domain under another's name constraint, and Envoy refuses
# a "_" under a name constraint. The own region has the same check
# (region_name in locals.hcl), with the same words.
rule "region_names" {
  condition = alltrue([
    for p in concat(flatten([for e in var.exports : e.peers]), [for i in var.imports : i.peer], keys(var.peers)) :
    can(regex("^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$", p))
  ])
  error_message = "a peer region (in exports[].peers, imports[].peer or a key of peers) is not one DNS label of letters, digits and - (at most 63 characters, no - at either end): it is the link trust domain <region>.link of the region link CA, and a part of the SNI names."
}

# The SNI names and the link trust domains hold the region names in lower
# case: two names that differ in case only are one region.
rule "peers_distinct_in_lower_case" {
  condition = (
    length(distinct([for p in keys(var.peers) : lower(p)])) == length(var.peers) &&
    alltrue([for e in var.exports : length(distinct([for p in e.peers : lower(p)])) == length(e.peers)])
  )
  error_message = "two keys of peers, or two peers of an export, differ in case only: the SNI names and the link identities hold the region names in lower case."
}

# peers only overrides the identity of a region an export or an import
# links with: a key no link names is a misspelt region.
rule "peers_linked" {
  condition = alltrue([
    for p in keys(var.peers) : contains(
      [for r in concat(flatten([for e in var.exports : e.peers]), [for i in var.imports : i.peer]) : lower(r)],
      lower(p),
    )
  ])
  error_message = "a key of peers is a region no export or import links with: peers overrides the identity of a linked peer region only."
}

# A pinned export port is one of the export ports, and no two exports share
# one. The default is the same as in local.export_upstream_port.
rule "export_local_ports_in_range" {
  condition = alltrue([
    for e in var.exports : e.local_port == null || (e.local_port >= var.local_port_base + 1 && e.local_port <= var.local_port_base + 89)
  ])
  error_message = "exports[].local_port is outside local_port_base + 1 to local_port_base + 89, the local ports of the exports."
}

rule "export_local_ports_distinct" {
  # Same default as local.export_upstream_port.
  condition = length(distinct([
    for i, e in var.exports : e.local_port != null ? e.local_port : var.local_port_base + 1 + i
  ])) == length(var.exports)
  error_message = "two exports have the same local port (local_port, or local_port_base + 1 + the index of an export without one): pin local_port on the exports after one that was removed."
}

# The local name of an import is a service of this region:
# <lower(peer)>-<service> when it is not given. Rules can't read locals, so
# the default is written in each rule that needs it and in
# local.import_routes; a change changes every copy.
rule "import_local_names_unique" {
  # Same default as import_local_names_are_services, services_distinct and local.import_routes.
  condition     = length(distinct([for i in var.imports : i.local_name != "" ? i.local_name : "${lower(i.peer)}-${i.service}"])) == length(var.imports)
  error_message = "two imports have the same local_name (an empty local_name is <lower-case peer>-<service>): each import is its own local service."
}

# The Envoy cluster of an import is named by its peer and service; one
# service of a peer is imported once, under one local name.
rule "imports_distinct" {
  condition     = length(distinct([for i in var.imports : "${lower(i.peer)}/${i.service}"])) == length(var.imports)
  error_message = "two imports name one service of one peer: import it once, under one local_name."
}

# The groups run in Norca's bridge network, which is IPv4 only: the link
# Envoys have no IPv6 address or route, so an IPv6 gateway is never
# reached. The pattern of addresses still reads [v6]:port so that this rule
# says why.
rule "addresses_ipv4" {
  condition     = alltrue(flatten([for i in var.imports : [for a in i.addresses : !can(regex("^\\[", a))]]))
  error_message = "an address of an import is an IPv6 address: the link Envoys run in the IPv4-only bridge network of their group, so the links go over IPv4. Give the gateway's IPv4 address or a DNS name with an A record."
}

rule "import_local_names_are_services" {
  # Same default as import_local_names_unique, services_distinct and local.import_routes.
  condition = alltrue([
    for i in var.imports : can(regex("^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$", i.local_name != "" ? i.local_name : "${lower(i.peer)}-${i.service}"))
  ])
  error_message = "the local_name of an import (<lower-case peer>-<service> when empty) is not a service name: letters, digits and -, at most 63 characters. Give local_name when <peer>-<service> is longer."
}

# The services of the module, the metrics services with metrics_enabled,
# and the imports' local names are all different services.
rule "services_distinct" {
  # Same default as import_local_names_unique, import_local_names_are_services and local.import_routes.
  condition = (
    length(distinct(concat(
      [var.service_name, var.inbound_mesh_service, var.outbound_service],
      var.metrics_enabled ? ["${var.service_name}-metrics", "${var.outbound_service}-metrics"] : [],
    ))) == (var.metrics_enabled ? 5 : 3) &&
    alltrue([
      for i in var.imports : !contains(
        concat(
          [var.service_name, var.inbound_mesh_service, var.outbound_service],
          var.metrics_enabled ? ["${var.service_name}-metrics", "${var.outbound_service}-metrics"] : [],
        ),
        i.local_name != "" ? i.local_name : "${lower(i.peer)}-${i.service}",
      )
    ])
  )
  error_message = "service_name, inbound_mesh_service, outbound_service, the metrics services (<service_name>-metrics and <outbound_service>-metrics with metrics_enabled) and the local names of the imports are different services."
}

rule "metrics_service_names" {
  condition     = !var.metrics_enabled || (strlen(var.service_name) <= 55 && strlen(var.outbound_service) <= 55)
  error_message = "with metrics_enabled, service_name and outbound_service have at most 55 characters: their metrics services <name>-metrics are service names of at most 63."
}

rule "export_ports" {
  condition     = length(var.exports) <= 89
  error_message = "at most 89 exports: their local ports are local_port_base + 1 to local_port_base + 89."
}

rule "import_ports" {
  condition     = var.local_port_base + 99 + length(var.imports) <= 65535
  error_message = "the local ports of the imports (local_port_base + 100 + their index) go past 65535: lower local_port_base."
}

# The injected sidecar of a mesh service listens in the group's network
# namespace on its dynamic port, mapped to the same number inside (To = -1).
# A local port in the dynamic port range could be the port of that listener.
rule "local_ports_not_dynamic" {
  condition     = var.local_port_base + 99 + length(var.imports) < 20000 || var.local_port_base > 32000
  error_message = "the local ports (local_port_base to local_port_base + 99 + the number of imports) overlap 20000-32000, the default dynamic port range of the clients, where the injected sidecars listen in the same network namespace: choose local_port_base below 20000 - 99 - the number of imports, or above 32000."
}

# On another host network than the default one, the scheduler does not
# keep the dynamic ports of the default network (the sidecars', the
# metrics') away from the link port's number, and both listen in the one
# network namespace of the group.
rule "link_port_not_dynamic_on_host_network" {
  condition     = var.host_network == "" || var.port < 20000 || var.port > 32000
  error_message = "with host_network, port is in 20000-32000, the default dynamic port range of the clients, where a dynamic port of the default network can have the same number in the group's network namespace: choose a link port below 20000 or above 32000."
}

# Two instances of a group with a static port never share a node: the
# second finds the port taken. distinct_hosts = false would not place them
# together, only leave them unplaced when no other node is left.
rule "distinct_hosts_with_static_ports" {
  condition = var.distinct_hosts || (
    (length(var.exports) == 0 || var.inbound_count == 1) &&
    (length(var.imports) == 0 || var.outbound_count == 1 || !var.metrics_enabled || var.metrics_port == 0)
  )
  error_message = "distinct_hosts = false with more than one instance of a group that has a static port (the inbound group's link port; with a static metrics_port, either group's metrics port): two instances can't share a node's static port, so they are never placed on one node. Keep distinct_hosts = true, or run one instance."
}

rule "link_port_not_local" {
  condition     = var.port < var.local_port_base || var.port >= var.local_port_base + 100 + length(var.imports)
  error_message = "port is one of the local ports (local_port_base to local_port_base + 99 + the number of imports): the link port is published on the node, the local ports never are."
}

# A static metrics port, as every static port, stays out of the dynamic
# port range, where the port may be taken by another allocation's dynamic
# port and the group not placed; and out of the local ports, which the
# metrics listener shares one network namespace with.
rule "metrics_port_not_dynamic" {
  condition     = !var.metrics_enabled || var.metrics_port == 0 || var.metrics_port + 1 < 20000 || var.metrics_port > 32000
  error_message = "metrics_port and metrics_port + 1 (the outbound group's) are in 20000-32000, the default dynamic port range of the clients: choose a port below 19999 or above 32000, or 0 for dynamic ports."
}

rule "metrics_port_not_local" {
  condition     = !var.metrics_enabled || var.metrics_port == 0 || var.metrics_port + 1 < var.local_port_base || var.metrics_port >= var.local_port_base + 100 + length(var.imports)
  error_message = "metrics_port or metrics_port + 1 is one of the local ports (local_port_base to local_port_base + 99 + the number of imports)."
}

rule "metrics_port_not_link" {
  condition     = !var.metrics_enabled || var.metrics_port == 0 || (var.port != var.metrics_port && var.port != var.metrics_port + 1)
  error_message = "metrics_port or metrics_port + 1 is the link port (port)."
}

rule "envoy_resources" {
  condition = (
    floor(var.envoy_resources.cpu) == var.envoy_resources.cpu &&
    var.envoy_resources.cpu >= 20 &&
    floor(var.envoy_resources.memory) == var.envoy_resources.memory &&
    var.envoy_resources.memory >= 32
  )
  error_message = "envoy_resources: cpu is a whole number of at least 20, memory a whole number of at least 32."
}

rule "envoy_binary" {
  condition     = var.envoy_driver != "exec" || var.envoy_binary != ""
  error_message = "envoy_driver = \"exec\" needs envoy_binary, the path of Envoy on the nodes."
}
