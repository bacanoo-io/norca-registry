# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The link table: the peers, their link identities, the links.
locals {
  # The own region as it is written in the SNI names and its link trust
  # domain, lower case as the peers write it.
  region = lower(rigger.region)

  # The peer regions follow from the links, lower case: those an export
  # names, those an import names.
  export_peer_regions = distinct(flatten([for e in var.exports : [for p in e.peers : lower(p)]]))
  import_peer_regions = distinct([for i in var.imports : lower(i.peer)])
  peer_regions        = distinct(concat(local.export_peer_regions, local.import_peer_regions))

  # The link trust domain of a region: <lower-case region>.link, under the
  # region link CA that every linked region trusts (one DNS label: the
  # rule region_names and the check region_name).
  link_trust_domain = { for r in distinct(concat([local.region], local.peer_regions)) : r => "${r}.link" }

  # Where a peer runs its region-link release: the defaults, or what peers
  # overrides (the keys of peers are region names, matched in lower case).
  peer_overrides = { for p, v in var.peers : lower(p) => v }

  peer_identity = {
    for p in local.peer_regions : p => {
      namespace      = try(local.peer_overrides[p].namespace, "default")
      job            = try(local.peer_overrides[p].job, "region-link")
      inbound_group  = try(local.peer_overrides[p].inbound_group, "inbound")
      outbound_group = try(local.peer_overrides[p].outbound_group, "outbound")
    }
  }

  # The link SPIFFE IDs of a peer's region-link job: the outbound group is
  # the link client this region admits, the inbound group the link gateway
  # this region verifies when it calls.
  peer_spiffe_outbound = {
    for p, v in local.peer_identity : p => "spiffe://${local.link_trust_domain[p]}/ns/${v.namespace}/job/${v.job}/group/${v.outbound_group}"
  }

  peer_spiffe_inbound = {
    for p, v in local.peer_identity : p => "spiffe://${local.link_trust_domain[p]}/ns/${v.namespace}/job/${v.job}/group/${v.inbound_group}"
  }

  # The local ports, inside the groups' network namespaces only.
  inbound_mesh_port = var.local_port_base
  outbound_app_port = var.local_port_base + 90
  # The port imports of the outbound group is dynamic on the node and this
  # port in the group's network namespace, where the outbound link Envoy
  # listens for every import: a number fixed by the settings, so the link
  # table names it without a runtime value.
  imports_port = var.local_port_base + 100
  # With metrics_enabled, the admin interface of each link Envoy, on
  # 127.0.0.1 in its group's network namespace: the same number in both
  # groups, never a port of the group, never published.
  envoy_admin_port = var.local_port_base + 91
  # An export's port is pinned (local_port) or local_port_base + 1 + its
  # index: the same default as the rule export_local_ports_distinct.
  export_upstream_port = { for i, e in var.exports : e.name => e.local_port != null ? e.local_port : var.local_port_base + 1 + i }

  # The SNI of a link names the export, the caller and the receiver:
  # <export>.<caller region>.<receiver region>.link. The receiver has one
  # chain per export and peer, each admitting that peer's link identity
  # only.
  export_chains = flatten([
    for e in var.exports : [
      for p in e.peers : {
        export        = e.name
        peer          = lower(p)
        sni           = "${e.name}.${lower(p)}.${local.region}.link"
        peer_spiffe   = local.peer_spiffe_outbound[lower(p)]
        upstream_port = local.export_upstream_port[e.name]
      }
    ]
  ])

  # The local name of each import, by index. The default local_name is the
  # same as in the rules import_local_names_unique,
  # import_local_names_are_services and services_distinct (rules can't read
  # locals); this is the one copy in the locals.
  import_local_names = [for im in var.imports : im.local_name != "" ? im.local_name : "${lower(im.peer)}-${im.service}"]

  # The mTLS name of an import's local service is the SNI name its
  # consumers' sidecars send and the DNS name they verify on the workload
  # certificate of the outbound group: <service>.service.<namespace>.<region>.norca,
  # lower case, the release's namespace and region.
  import_routes = [
    for i, im in var.imports : {
      peer        = lower(im.peer)
      service     = im.service
      local_name  = local.import_local_names[i]
      mtls_name   = lower("${local.import_local_names[i]}.service.${rigger.namespace}.${rigger.region}.norca")
      sni         = "${im.service}.${local.region}.${lower(im.peer)}.link"
      addresses   = im.addresses
      peer_spiffe = local.peer_spiffe_inbound[lower(im.peer)]
      # The connection attempts of a link: always three, whatever the
      # addresses. A gateway that refuses the connection or the handshake
      # gets the next try, which goes to another gateway when there is one
      # and to the same one again when the import has one address. The
      # number must not depend on the addresses: it is a field of the
      # import's filter chain, and a changed chain is drained, cutting its
      # established links, while a change of the addresses alone changes
      # only the import's cluster.
      connect_attempts = 3
    }
  ]
}

# The link Envoy tasks: driver, image, arguments and the files their
# templates write.
locals {
  container = contains(["docker", "podman"], var.envoy_driver)

  # Norca does not ship Envoy: the image of the node meta when the values
  # name none, as the injected sidecars use it.
  envoy_image = var.envoy_image != "" ? var.envoy_image : runtime("meta.norca.mtls.envoy_image")
  envoy_level = var.envoy_log_level != "" ? var.envoy_log_level : runtime("meta.norca.mtls.envoy_log_level")

  # The paths as the task sees them. The link certificate, its key and the
  # link bundle are the files of the mtls hook in the secrets directory
  # (mtls { link = true }): the templates name them through
  # NORCA_SECRETS_DIR, because a task in a container or a chroot does not
  # see the paths of the client.
  task_dir  = runtime_env("NORCA_TASK_DIR")
  mtls_dir  = "${runtime_env("NORCA_SECRETS_DIR")}/mtls"
  envoy_dir = "${local.task_dir}/envoy"

  # The link certificate (leaf and intermediate) and the link bundle (the
  # root of the region link CA) as SDS secrets in files of the job. Envoy
  # reads the files again when a file is moved into their directory, as the
  # mtls hook writes them: a renewal reaches the listeners and clusters
  # without a restart and without dropping a link.
  envoy_link_cert_secret = {
    resources = [{
      "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.Secret"
      name    = "link"
      tls_certificate = {
        certificate_chain = { filename = "${local.mtls_dir}/link-cert.pem" }
        private_key       = { filename = "${local.mtls_dir}/link-key.pem" }
        watched_directory = { path = local.mtls_dir }
      }
    }]
  }

  envoy_link_bundle_secret = {
    resources = [{
      "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.Secret"
      name    = "link-bundle"
      validation_context = {
        trusted_ca        = { filename = "${local.mtls_dir}/link-bundle.pem" }
        watched_directory = { path = local.mtls_dir }
      }
    }]
  }

  # Towards the local mesh (the outbound group's imports listener): the
  # workload certificate of the group, whose DNS names are the mTLS names of
  # its services, the imports among them; and the region's workload bundle,
  # which the mesh clients' certificates chain to. Both are files of the
  # mtls hook, read again when their directory changes: a renewal, a CA
  # rotation and a new certificate for an added import reach the listener
  # without a restart.
  envoy_cert_secret = {
    resources = [{
      "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.Secret"
      name    = "workload"
      tls_certificate = {
        certificate_chain = { filename = "${local.mtls_dir}/cert.pem" }
        private_key       = { filename = "${local.mtls_dir}/key.pem" }
        watched_directory = { path = local.mtls_dir }
      }
    }]
  }

  envoy_bundle_secret = {
    resources = [{
      "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.Secret"
      name    = "workload-bundle"
      validation_context = {
        trusted_ca        = { filename = "${local.mtls_dir}/bundle.pem" }
        watched_directory = { path = local.mtls_dir }
      }
    }]
  }

  # A link that carries no byte for an hour is closed, in each link Envoy as
  # in each mesh sidecar on its way (Envoy's default of the TCP proxy, which
  # the sidecars keep). It is written out so that the configuration says
  # it; a longer time here would change nothing while the sidecars close at
  # one hour, so it is not a value of the module.
  link_idle_timeout = "3600s"

  # With metrics_enabled, each link Envoy has its admin interface on
  # 127.0.0.1 only, and a listener on the port metrics that forwards
  # GET /stats/prometheus, and nothing else, to it: the admin interface's
  # other endpoints (/quitquitquit, /logging, ...) stay out of reach. The
  # admin port is a local port (envoy_admin_port), not a port of the group:
  # a port of a bridge group gets a port on the node, which would publish
  # nothing but still take a node port. Both are fixed by the module's
  # settings, so they are static resources of the bootstrap, not a part of
  # the link table.
  envoy_admin = {
    for k, v in {
      admin = { address = { socket_address = { address = "127.0.0.1", port_value = local.envoy_admin_port } } }
    } : k => v if var.metrics_enabled
  }

  envoy_metrics_listeners = var.metrics_enabled ? [{
    name    = "norca_metrics"
    address = { socket_address = { address = "0.0.0.0", port_value = runtime_env("NORCA_PORT_metrics") } }
    filter_chains = [{
      filters = [{
        name = "envoy.filters.network.http_connection_manager"
        typed_config = {
          "@type"     = "type.googleapis.com/envoy.extensions.filters.network.http_connection_manager.v3.HttpConnectionManager"
          stat_prefix = "norca_metrics"
          route_config = {
            virtual_hosts = [{
              name    = "metrics"
              domains = ["*"]
              routes = [{
                match = {
                  path    = "/stats/prometheus"
                  headers = [{ name = ":method", string_match = { exact = "GET" } }]
                }
                route = { cluster = "norca_envoy_admin" }
              }]
            }]
          }
          http_filters = [{
            name         = "envoy.filters.http.router"
            typed_config = { "@type" = "type.googleapis.com/envoy.extensions.filters.http.router.v3.Router" }
          }]
        }
      }]
    }]
  }] : []

  envoy_metrics_clusters = var.metrics_enabled ? [{
    name            = "norca_envoy_admin"
    type            = "STATIC"
    connect_timeout = "1s"
    load_assignment = {
      cluster_name = "norca_envoy_admin"
      endpoints = [{
        lb_endpoints = [{
          endpoint = { address = { socket_address = { address = "127.0.0.1", port_value = local.envoy_admin_port } } }
        }]
      }]
    }
  }] : []

  # The bootstrap of a link Envoy, a part of the job: the node (SDS from a
  # file needs its id and cluster, as the sidecars set them), the metrics,
  # and the listeners and clusters of the link table from the files of
  # local/envoy/xds (file-based LDS and CDS). A file moved into that
  # directory has Envoy read both files again: it adds, changes and removes
  # the listeners, filter chains and clusters in place, and drains only the
  # filter chains that changed or went away.
  envoy_bootstrap = {
    for d, cluster in { inbound = var.service_name, outbound = var.outbound_service } : d => merge({
      node = {
        id      = "${runtime_env("NORCA_ALLOC_ID")}-${runtime_env("NORCA_TASK_NAME")}"
        cluster = cluster
      }
      dynamic_resources = {
        for k, file in { lds_config = "lds.json", cds_config = "cds.json" } : k => {
          path_config_source = {
            path              = "${local.envoy_dir}/xds/${file}"
            watched_directory = { path = "${local.envoy_dir}/xds" }
          }
          resource_api_version = "V3"
        }
      }
      static_resources = {
        listeners = local.envoy_metrics_listeners
        clusters  = local.envoy_metrics_clusters
      }
    }, local.envoy_admin)
  }
}

# The link table as Envoy resources: one LDS and one CDS file per direction,
# rendered here and written into the Variable of the direction
# (links.var.hcl). A link change rewrites the Variables only; the templates
# of the tasks write the files again and Envoy applies them while running.
# Each export x peer and each import is its own filter chain or cluster, and
# nothing at the listener level depends on the link table: a change drains
# only the chains it adds, changes or removes.
locals {
  # The Variables hold no runtime value: where the files name a file of the
  # task, they hold these tokens, which the templates replace with
  # NORCA_TASK_DIR and NORCA_SECRETS_DIR of the task (they differ by driver).
  # The SDS files are in the task directory and name the secrets themselves;
  # the RBAC file of the intentions is read through ECDS, which has no such
  # indirection, so the link table names it in the secrets directory.
  xds_task_dir    = "@@NORCA_TASK_DIR@@"
  xds_secrets_dir = "@@NORCA_SECRETS_DIR@@"

  # Each chain and cluster towards a peer serves or presents the link
  # certificate, and trusts the link bundle only, through the SDS files of
  # the job.
  xds_link_cert_sds = [{
    name = "link"
    sds_config = {
      path_config_source   = { path = "${local.xds_task_dir}/envoy/sds-link-cert.json" }
      resource_api_version = "V3"
    }
  }]

  # A chain admits, and a cluster verifies, exactly one link SPIFFE ID: the
  # peer's outbound group (inbound chains) or its inbound group (import
  # clusters). The URI SAN is matched exactly: a link leaf has no DNS name.
  xds_link_validation = {
    for id in distinct(concat(values(local.peer_spiffe_outbound), values(local.peer_spiffe_inbound))) : id => {
      default_validation_context = {
        match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = id } }]
      }
      validation_context_sds_secret_config = {
        name = "link-bundle"
        sds_config = {
          path_config_source   = { path = "${local.xds_task_dir}/envoy/sds-link-bundle.json" }
          resource_api_version = "V3"
        }
      }
    }
  }

  # The imports listener serves the workload certificate and admits a client
  # certificate of the region's workload CA, through the SDS files of the
  # job; who may reach which import is the RBAC filter's to decide.
  xds_workload_cert_sds = [{
    name = "workload"
    sds_config = {
      path_config_source   = { path = "${local.xds_task_dir}/envoy/sds-cert.json" }
      resource_api_version = "V3"
    }
  }]

  xds_workload_bundle_sds = {
    name = "workload-bundle"
    sds_config = {
      path_config_source   = { path = "${local.xds_task_dir}/envoy/sds-bundle.json" }
      resource_api_version = "V3"
    }
  }

  # The intentions of the region for the imports (mtls envoy_rbac): the
  # client writes them as a network RBAC filter into rbac.json of the mtls
  # directory, an ECDS file with the resource norca-intentions, and writes it
  # again when the intentions or the group's services change. Per import,
  # it allows the callers the intentions allow, for the import's mTLS name
  # (the SNI); before the first read of the intentions it denies every
  # connection. Envoy reads the file again when a file is moved into the
  # directory, and applies a new version to new connections only: an
  # established connection of a caller whose intention was removed stays
  # until it closes.
  xds_intentions_filter = {
    name = "norca-intentions"
    config_discovery = {
      config_source = {
        path_config_source = {
          path              = "${local.xds_secrets_dir}/mtls/rbac.json"
          watched_directory = { path = "${local.xds_secrets_dir}/mtls" }
        }
      }
      type_urls = ["type.googleapis.com/envoy.extensions.filters.network.rbac.v3.RBAC"]
    }
  }

  xds_listener_type = "type.googleapis.com/envoy.config.listener.v3.Listener"
  xds_cluster_type  = "type.googleapis.com/envoy.config.cluster.v3.Cluster"

  xds_tls_inspector = [{
    name         = "envoy.filters.listener.tls_inspector"
    typed_config = { "@type" = "type.googleapis.com/envoy.extensions.filters.listener.tls_inspector.v3.TlsInspector" }
  }]

  # The inbound link Envoy: one listener on the link port, one filter chain
  # per export and peer, chosen by the SNI name. A chain requires a client
  # certificate that chains to the link root and carries the link SPIFFE ID
  # of the peer's outbound group, and forwards to the local port of the
  # export, where the sidecar of the inbound mesh service takes the stream
  # into the mesh. A name with no chain is closed: there is no default chain.
  inbound_lds = {
    resources = [{
      "@type" = local.xds_listener_type
      # IPv4: the group's bridge network has no IPv6, and the node's link
      # port maps to this listener over IPv4 only.
      name             = "link"
      address          = { socket_address = { address = "0.0.0.0", port_value = var.port } }
      listener_filters = local.xds_tls_inspector
      filter_chains = [
        for c in local.export_chains : {
          name               = "${c.export}.${c.peer}"
          filter_chain_match = { server_names = [c.sni] }
          transport_socket = {
            name = "envoy.transport_sockets.tls"
            typed_config = {
              "@type"                    = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.DownstreamTlsContext"
              require_client_certificate = true
              common_tls_context = {
                tls_certificate_sds_secret_configs = local.xds_link_cert_sds
                combined_validation_context        = local.xds_link_validation[c.peer_spiffe]
              }
            }
          }
          filters = [{
            name = "envoy.filters.network.tcp_proxy"
            typed_config = {
              "@type"      = "type.googleapis.com/envoy.extensions.filters.network.tcp_proxy.v3.TcpProxy"
              stat_prefix  = "export_${c.export}_${c.peer}"
              cluster      = "export_${c.export}"
              idle_timeout = local.link_idle_timeout
            }
          }]
        }
      ]
    }]
  }

  inbound_cds = {
    resources = [
      for e in var.exports : {
        "@type"         = local.xds_cluster_type
        name            = "export_${e.name}"
        type            = "STATIC"
        connect_timeout = "5s"
        load_assignment = {
          cluster_name = "export_${e.name}"
          endpoints = [{
            lb_endpoints = [{
              endpoint = { address = { socket_address = { address = "127.0.0.1", port_value = local.export_upstream_port[e.name] } } }
            }]
          }]
        }
      }
    ]
  }

  # The outbound link Envoy: one listener on the port imports, where the mesh
  # clients' sidecars connect to an import's service with mesh mTLS, and one
  # filter chain per import, chosen by the SNI name the sidecar sends (the
  # import's mTLS name). A chain serves the workload certificate, requires a
  # client certificate of the region's workload CA, applies the intentions
  # (the RBAC filter of the client's file), then proxies to the import's
  # cluster. A name with no chain is closed: there is no default chain. As on
  # the link listener, nothing at the listener level depends on the imports:
  # adding or removing an import adds or removes its chain only.
  outbound_lds = {
    resources = [{
      "@type"          = local.xds_listener_type
      name             = "imports"
      address          = { socket_address = { address = "0.0.0.0", port_value = local.imports_port } }
      listener_filters = local.xds_tls_inspector
      filter_chains = [
        for r in local.import_routes : {
          name               = r.local_name
          filter_chain_match = { server_names = [r.mtls_name] }
          transport_socket = {
            name = "envoy.transport_sockets.tls"
            typed_config = {
              "@type"                    = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.DownstreamTlsContext"
              require_client_certificate = true
              common_tls_context = {
                tls_certificate_sds_secret_configs   = local.xds_workload_cert_sds
                validation_context_sds_secret_config = local.xds_workload_bundle_sds
              }
            }
          }
          filters = [
            local.xds_intentions_filter,
            {
              name = "envoy.filters.network.tcp_proxy"
              typed_config = {
                "@type"      = "type.googleapis.com/envoy.extensions.filters.network.tcp_proxy.v3.TcpProxy"
                stat_prefix  = "import_${r.peer}_${r.service}"
                cluster      = "import_${r.peer}_${r.service}"
                idle_timeout = local.link_idle_timeout
                # A gateway that refuses the connection or the handshake
                # between two health checks: the link tries again, at
                # another gateway when the import has more than one.
                max_connect_attempts = r.connect_attempts
              }
            },
          ]
        }
      ]
    }]
  }

  outbound_cds = {
    resources = [
      for r in local.import_routes : {
        "@type" = local.xds_cluster_type
        name    = "import_${r.peer}_${r.service}"
        # A DNS cluster in the form of Envoy's cluster extension (the
        # top-level DNS fields of type STRICT_DNS are deprecated): every
        # address of a name is a gateway of its own, resolved again every
        # 5 seconds (Envoy's default, written out); an IP address resolves
        # to itself. The bridge network is IPv4 only: a name's AAAA records
        # would be gateways no link reaches (the rule addresses_ipv4 refuses
        # IPv6 addresses).
        cluster_type = {
          name = "envoy.cluster.dns"
          typed_config = {
            "@type"                          = "type.googleapis.com/envoy.extensions.clusters.dns.v3.DnsCluster"
            dns_refresh_rate                 = "5s"
            dns_lookup_family                = "V4_ONLY"
            all_addresses_in_single_endpoint = false
          }
        }
        connect_timeout = "5s"
        load_assignment = {
          cluster_name = "import_${r.peer}_${r.service}"
          endpoints = [{
            # host:port, the host an IPv4 address or a DNS name.
            lb_endpoints = [
              for a in r.addresses : {
                endpoint = { address = { socket_address = {
                  address    = regex_replace(a, ":[0-9]+$", "")
                  port_value = tonumber(regex(":([0-9]+)$", a)[0])
                } } }
              }
            ]
          }]
        }
        # A gateway that does not take a connection gets no new links. The
        # check connects without TLS: the gateway closes a connection
        # without an SNI name, while a TLS check would pass the gateway and
        # open a connection to the exported service. So the check shows
        # that a gateway listens, not that its certificate is right.
        health_checks = [{
          timeout                         = "5s"
          interval                        = "10s"
          unhealthy_threshold             = 2
          healthy_threshold               = 1
          tcp_health_check                = {}
          transport_socket_match_criteria = { health_check = "tcp" }
        }]
        # Envoy's panic mode would send links to every gateway, the failing
        # ones too, once fewer than half pass the check; with 0 a link goes
        # only to a gateway that passes, and fails at once when none does.
        common_lb_config = { healthy_panic_threshold = { value = 0 } }
        transport_socket_matches = [{
          name  = "health_check"
          match = { health_check = "tcp" }
          transport_socket = {
            name         = "envoy.transport_sockets.raw_buffer"
            typed_config = { "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.raw_buffer.v3.RawBuffer" }
          }
        }]
        # The links: mTLS to the peer's gateway.
        transport_socket = {
          name = "envoy.transport_sockets.tls"
          typed_config = {
            "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.UpstreamTlsContext"
            sni     = r.sni
            common_tls_context = {
              tls_certificate_sds_secret_configs = local.xds_link_cert_sds
              combined_validation_context        = local.xds_link_validation[r.peer_spiffe]
            }
          }
        }
      }
    ]
  }

  # The directions that have links: a direction is a group only with links
  # in it, and has a Variable only then.
  link_directions = [for d, n in { inbound = length(var.exports), outbound = length(var.imports) } : d if n > 0]

  link_tables = {
    for d, t in {
      inbound  = { listeners = local.inbound_lds, clusters = local.inbound_cds }
      outbound = { listeners = local.outbound_lds, clusters = local.outbound_cds }
    } : d => t if contains(local.link_directions, d)
  }

  # The Variable of a direction: nomad/jobs/<job>/<group>, which the tasks
  # of that group read by their workload identity, without an ACL policy.
  # Its items are the LDS and the CDS file.
  link_variables = {
    for d, t in local.link_tables : d => {
      path  = "nomad/jobs/${var.job_name}/${d}"
      items = { listeners = jsonencode(t.listeners), clusters = jsonencode(t.clusters) }
    }
  }

  # The templates that write the files of local/envoy/xds from the Variable:
  # change_mode noop, Envoy watches the directory. Norca's template runner
  # writes a file into a temporary file of the same directory and renames it
  # (consul-template's atomic write), so Envoy, which reads the files again
  # when a file is moved into the watched directory, never reads half a
  # file. Before the Variable is fetched the template waits; no failure in
  # an else branch. The tokens stand inside JSON strings: the task's
  # directories go in JSON-escaped (toJSON without its quotes), as Rigger
  # writes a runtime value into the JSON of the other files.
  xds_dir_json = {
    for token, env in { (local.xds_task_dir) = "NORCA_TASK_DIR", (local.xds_secrets_dir) = "NORCA_SECRETS_DIR" } :
    token => "(env \"${env}\" | toJSON | trimPrefix \"\\\"\" | trimSuffix \"\\\"\")"
  }

  xds_replace = join(" ", [for token, value in local.xds_dir_json : "| replaceAll \"${token}\" ${value}"])

  # The templates are written in the order of this map's keys, clusters
  # before listeners: on the first start CDS has the clusters the listeners
  # name, and a change writes cds.json first, so that a new chain's cluster
  # is there when its listener update comes. Envoy reads both files again on
  # each move into the directory, so the order is a help, not a guarantee.
  xds_templates = {
    for d in local.link_directions : d => [
      for item, file in { clusters = "cds.json", listeners = "lds.json" } : {
        destination                = "local/envoy/xds/${file}"
        data                       = "{{ with nomadVar \"${local.link_variables[d].path}\" }}{{ (index . \"${item}\").Value ${local.xds_replace} }}{{ end }}"
      }
    ]
  }
}

# The two groups by direction. They differ only in these values: the job
# writes both from one group block, with one link task.
locals {
  # The ports of a group on the node. With metrics_enabled: the metrics
  # listener only (dynamic, or metrics_port for the inbound group and
  # metrics_port + 1 for the outbound group), on the default network of the
  # node, where the collector of the node scrapes it; host_network is the
  # link port's only. The admin interface is a local port.
  metrics_ports = {
    for d in ["inbound", "outbound"] : d => var.metrics_enabled ? {
      metrics = {
        static       = var.metrics_port > 0 ? var.metrics_port + (d == "outbound" ? 1 : 0) : null
        to           = null
        host_network = null
      }
    } : {}
  }

  # What each direction's group is made of.
  directions = {
    inbound = {
      count = var.inbound_count

      # The link port is the only port on the node besides the metrics. The
      # local ports of the exports are listeners of the sidecar inside the
      # network namespace.
      ports = merge({
        link = {
          static       = var.port
          to           = var.port
          host_network = var.host_network == "" ? null : var.host_network
        }
      }, local.metrics_ports.inbound)

      # The services in mtls modes.
      services = [
        # The link listener: its link certificate (mode app, link) is the one
        # the peers verify, and its name is the source of this region's
        # intentions to the exported services.
        { name = var.service_name, port = "link", mtls = "app", link = true, rbac = false, upstreams = [] },
        # The way into the mesh: Norca injects the sidecar, which listens on
        # the local port of each export and calls the service with mesh
        # mTLS. Nothing listens on the service's own port; it registers on
        # the port of its sidecar.
        {
          name = var.inbound_mesh_service
          port = tostring(local.inbound_mesh_port)
          mtls = "sidecar"
          link = false
          rbac = false
          upstreams = [
            for e in var.exports : {
              label      = "export-${e.name}"
              service    = e.service
              namespace  = e.namespace != "" ? e.namespace : rigger.namespace
              local_port = local.export_upstream_port[e.name]
            }
          ]
        },
      ]

      # The statistics of the link Envoy, without mTLS, for the collector.
      metrics_service = "${var.service_name}-metrics"

      # The SDS files the link table of the direction names besides those of
      # the link certificate.
      files = []
    }

    outbound = {
      count = var.outbound_count

      # One port on the node besides the metrics: imports, dynamic, which
      # the mesh clients' sidecars reach for every import. In the network
      # namespace it is imports_port, where the link Envoy listens.
      ports = merge({
        imports = {
          static       = null
          to           = local.imports_port
          host_network = null
        }
      }, local.metrics_ports.outbound)

      services = concat(
        [
          # The client certificate of the links (mode app, link): the peers
          # admit the link identity of this group. Nothing listens on its
          # port, which is not published either; the service is there for
          # the identity.
          { name = var.outbound_service, port = tostring(local.outbound_app_port), mtls = "app", link = true, rbac = false, upstreams = [] },
        ],
        # One service per import, in mode app on the port imports: the link
        # Envoy takes the mesh clients' mTLS itself, with the workload
        # certificate, whose DNS names are the services of the group. With
        # envoy_rbac the client writes the intentions for these services as
        # the RBAC file the link Envoy loads. Adding an import adds an
        # app-mode service, which changes no sidecar: an in-place update, and
        # the client issues a certificate with the new name at once.
        [for r in local.import_routes : { name = r.local_name, port = "imports", mtls = "app", link = false, rbac = true, upstreams = [] }],
      )

      metrics_service = "${var.outbound_service}-metrics"

      files = [
        { destination = "local/envoy/sds-cert.json", data = jsonencode(local.envoy_cert_secret), change_mode = null },
        { destination = "local/envoy/sds-bundle.json", data = jsonencode(local.envoy_bundle_secret), change_mode = null },
      ]
    }
  }

  # A direction is a group only with links in it. Its files: the bootstrap,
  # the SDS files of the link certificate and the link bundle, the outbound
  # group's SDS files of the workload certificate and bundle (all fixed by
  # the module's settings), and the link table from its Variable.
  groups = {
    for d in local.link_directions : d => merge(local.directions[d], {
      files = concat(
        [
          { destination = "local/envoy/${d}.json", data = jsonencode(local.envoy_bootstrap[d]), change_mode = null },
          { destination = "local/envoy/sds-link-cert.json", data = jsonencode(local.envoy_link_cert_secret), change_mode = null },
          { destination = "local/envoy/sds-link-bundle.json", data = jsonencode(local.envoy_link_bundle_secret), change_mode = null },
        ],
        local.directions[d].files,
        [for t in local.xds_templates[d] : merge(t, { change_mode = "noop" })],
      )
    })
  }
}

# The own region is the link trust domain <region>.link and a part of every
# SNI name, as a peer region is (the rule region_names, with the same
# words).
check "region_name" {
  condition     = can(regex("^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$", rigger.region))
  error_message = "the name of this region is not one DNS label of letters, digits and - (at most 63 characters, no - at either end): it is the link trust domain <region>.link of the region link CA, and a part of the SNI names."
}

check "no_link_to_itself" {
  condition     = !contains(local.peer_regions, local.region)
  error_message = "an export or an import names the own region as its peer: a region links to other regions only."
}

# A Variable holds at most 64 KiB (the length of its item names and values;
# the link table is ASCII): one inbound filter chain (export x peer) takes
# about 1.2 KB, an export's cluster 0.3 KB; one import about 3.2 KB, its
# chain (TLS and the intentions filter) 1.2 KB and its cluster 1.8 KB with
# two gateway addresses (measured on the render, 2026-12-17: 20 imports with
# names of 7 to 10 letters take 64088 bytes).
check "link_table_size" {
  condition = alltrue([
    for d, v in local.link_variables : strlen(join("", concat(keys(v.items), values(v.items)))) <= 65536
  ])
  error_message = "the link table of a direction is more than the 64 KiB a Variable holds (nomad/jobs/<job_name>/inbound or /outbound): about 50 export x peer chains, or 18 to 20 imports, fit in one release. To split the links, pair a second release here with a matching second release in each peer it links with (each with its own job_name, port and service names, and peers naming its partner release): a region admits one link identity per peer region, so pointing peers of this release at another release would cut this release's links (see the README)."
}
