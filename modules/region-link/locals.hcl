# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The link table: what the inbound and outbound groups are built from.
locals {
  # The own region as it is written in the SNI names. The peers write it as
  # a key of their peers, lower case here as there.
  region = lower(rigger.region)

  # The trust domain of a peer: given, or Norca's default of its region
  # name (defaultMTLSTrustDomain): lower case, a character outside
  # [a-z0-9._-] as -, "global" for an empty name, then .norca.
  peer_trust_domain = {
    for p, v in var.peers : p => (
      v.trust_domain != "" ? v.trust_domain :
      "${coalesce(regex_replace(lower(p), "[^a-z0-9._-]", "-"), "global")}.norca"
    )
  }

  # The SPIFFE IDs of a peer's region-link job: the outbound group is the
  # link client this region admits, the inbound group the link gateway this
  # region verifies when it calls.
  peer_spiffe_outbound = {
    for p, v in var.peers : p => "spiffe://${local.peer_trust_domain[p]}/ns/${v.namespace}/job/${v.job}/group/${v.outbound_group}"
  }

  peer_spiffe_inbound = {
    for p, v in var.peers : p => "spiffe://${local.peer_trust_domain[p]}/ns/${v.namespace}/job/${v.job}/group/${v.inbound_group}"
  }

  # The CA bundle of a peer as a file of a link task: its name in the task's
  # local directory, and the destination of the template that writes it
  # from the Variable. Envoy reads it as local.peer_ca_task_file, through
  # the SDS file local.peer_ca_sds_file.
  peer_ca_name = { for p in keys(var.peers) : p => "peers/${p}.pem" }
  peer_ca_file = { for p, n in local.peer_ca_name : p => "local/${n}" }

  # The Variable with the CA bundles (peer-cas.var.hcl), one item per peer:
  # the path of the job, which its tasks read by their workload identity.
  peer_ca_variable = "nomad/jobs/${var.job_name}"

  # The template that writes a peer's bundle from the Variable. Without the
  # Variable, or before it is fetched, the template waits; no failure in an
  # else branch.
  peer_ca_template = {
    for p in keys(var.peers) : p => "{{ with nomadVar \"${local.peer_ca_variable}\" }}{{ (index . \"${p}\").Value }}{{ end }}"
  }

  # The local ports, inside the groups' network namespaces only.
  inbound_mesh_port = var.local_port_base
  outbound_app_port = var.local_port_base + 90
  # With metrics_enabled, the admin interface of each link Envoy, on
  # 127.0.0.1 in its group's network namespace: the same number in both
  # groups, never a port of the group, never published.
  envoy_admin_port     = var.local_port_base + 91
  export_upstream_port = { for i, e in var.exports : e.name => var.local_port_base + 1 + i }

  # The SNI of a link names the export, the caller and the receiver:
  # <export>.<caller region>.<receiver region>.link. The receiver has one
  # chain per export and peer, each trusting that peer only.
  export_chains = flatten([
    for e in var.exports : [
      for p in e.peers : {
        export        = e.name
        peer          = p
        sni           = "${e.name}.${lower(p)}.${local.region}.link"
        ca_file       = local.peer_ca_file[p]
        upstream_port = local.export_upstream_port[e.name]
      }
    ]
  ])

  # The default local_name is the same as in the rules
  # import_local_names_unique, import_local_names_are_services and
  # services_distinct.
  import_routes = [
    for i, im in var.imports : {
      peer       = im.peer
      service    = im.service
      local_name = im.local_name != "" ? im.local_name : "${lower(im.peer)}-${im.service}"
      port       = var.local_port_base + 100 + i
      sni        = "${im.service}.${local.region}.${lower(im.peer)}.link"
      addresses  = im.addresses
      ca_file    = local.peer_ca_file[im.peer]
      # The connection attempts of a link: one per gateway address, at most
      # three; three when an address is a DNS name, which may resolve to
      # several gateways.
      connect_attempts = anytrue([
        for a in im.addresses : !can(regex("^[0-9]{1,3}(\\.[0-9]{1,3}){3}:[0-9]+$", a))
      ]) ? 3 : min(length(im.addresses), 3)
    }
  ]

  import_port = { for r in local.import_routes : r.local_name => r.port }
}

# The link Envoy tasks: driver, image, arguments and the files their
# templates write.
locals {
  container = contains(["docker", "podman"], var.envoy_driver)

  # Norca does not ship Envoy: the image of the node meta when the values
  # name none, as the injected sidecars use it.
  envoy_image = var.envoy_image != "" ? var.envoy_image : runtime("meta.norca.mtls.envoy_image")
  envoy_level = var.envoy_log_level != "" ? var.envoy_log_level : runtime("meta.norca.mtls.envoy_log_level")

  # The paths as the task sees them. The certificate, its key and the own
  # bundle are the files of the mtls hook in the secrets directory: the
  # template names them through NORCA_SECRETS_DIR, because in a template
  # NORCA_MTLS_CERT_FILE and NORCA_MTLS_KEY_FILE name the files on the
  # client, which a task in a container or a chroot does not see.
  task_dir  = runtime_env("NORCA_TASK_DIR")
  mtls_dir  = "${runtime_env("NORCA_SECRETS_DIR")}/mtls"
  envoy_dir = "${local.task_dir}/envoy"

  # NORCA_TASK_DIR is the task's local directory: the template destination
  # local/peers/<peer>.pem is <task dir>/peers/<peer>.pem in the task.
  peer_ca_task_file = { for p, n in local.peer_ca_name : p => "${local.task_dir}/${n}" }

  # A peer's CA bundle reaches Envoy through file-based SDS: the secret
  # peer-ca-<peer> in its own file names the bundle's file and watches the
  # directory of the bundles. A new bundle (the template of the Variable
  # moves the file in) is read again without a restart; established
  # connections stay, new handshakes use the new bundle. The SDS files are
  # a part of the job, the bundles are not.
  peer_ca_sds_name = { for p in keys(var.peers) : p => "local/envoy/peer-ca-${p}.json" }

  envoy_peer_ca_secret = {
    for p in keys(var.peers) : p => {
      resources = [{
        "@type" = "type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.Secret"
        name    = "peer-ca-${p}"
        validation_context = {
          trusted_ca        = { filename = local.peer_ca_task_file[p] }
          watched_directory = { path = "${local.task_dir}/peers" }
        }
      }]
    }
  }

  # A chain or a cluster trusts its peer's bundle (from SDS) and admits
  # exactly one SPIFFE ID (static, in the job).
  envoy_peer_validation = {
    for p in keys(var.peers) : p => {
      for dir, id in { inbound = local.peer_spiffe_outbound[p], outbound = local.peer_spiffe_inbound[p] } : dir => {
        default_validation_context = {
          match_typed_subject_alt_names = [{ san_type = "URI", matcher = { exact = id } }]
        }
        validation_context_sds_secret_config = {
          name = "peer-ca-${p}"
          sds_config = {
            path_config_source = {
              path = "${local.envoy_dir}/peer-ca-${p}.json"
              # A secret Envoy refused (an empty bundle: the peer's item
              # missing from the Variable) is read again when a bundle
              # comes; the secret's own watched_directory works only once
              # Envoy has taken it.
              watched_directory = { path = "${local.task_dir}/peers" }
            }
            resource_api_version = "V3"
          }
        }
      }
    }
  }

  # The peers whose CA bundles a group trusts, each once: the inbound group
  # those that an export names, the outbound group those that an import
  # names.
  inbound_peers  = distinct(flatten([for e in var.exports : e.peers]))
  outbound_peers = distinct([for i in var.imports : i.peer])

  # The workload certificate as an SDS secret in a file. Envoy reads the
  # certificate and the key again when a file is moved into their directory,
  # as the mtls hook writes them: a renewal reaches the listeners without a
  # restart and without dropping a link.
  envoy_sds_cert = {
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

  envoy_cert_sds = [{
    name = "workload"
    sds_config = {
      path_config_source   = { path = "${local.envoy_dir}/sds-cert.json" }
      resource_api_version = "V3"
    }
  }]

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
  # nothing but still take a node port.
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

  # The inbound link Envoy: one listener on the link port, one filter chain
  # per export and peer, chosen by the SNI name. A chain requires a client
  # certificate that chains to its peer's CA bundle and carries the SPIFFE ID
  # of the peer's outbound group, and forwards to the local port of the
  # export, where the sidecar of the inbound mesh service takes the stream
  # into the mesh. A name with no chain is closed: there is no default chain.
  envoy_inbound = merge({
    # SDS from a file needs the node's id and cluster, as the sidecars set
    # them: the allocation and task, the service.
    node = {
      id      = "${runtime_env("NORCA_ALLOC_ID")}-${runtime_env("NORCA_TASK_NAME")}"
      cluster = var.service_name
    }
    static_resources = {
      listeners = concat([{
        # IPv4: the group's bridge network has no IPv6, and the node's link
        # port maps to this listener over IPv4 only.
        name    = "link"
        address = { socket_address = { address = "0.0.0.0", port_value = var.port } }
        listener_filters = [{
          name         = "envoy.filters.listener.tls_inspector"
          typed_config = { "@type" = "type.googleapis.com/envoy.extensions.filters.listener.tls_inspector.v3.TlsInspector" }
        }]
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
                  tls_certificate_sds_secret_configs = local.envoy_cert_sds
                  # The peer's outbound group: its CA bundle and its SPIFFE ID.
                  combined_validation_context = local.envoy_peer_validation[c.peer].inbound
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
      }], local.envoy_metrics_listeners)
      clusters = concat([
        for e in var.exports : {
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
      ], local.envoy_metrics_clusters)
    }
  }, local.envoy_admin)

  # The outbound link Envoy: one listener per import on 127.0.0.1 and the
  # import's local port, where the sidecar of the import's service hands over
  # the streams of the mesh clients, and a TCP proxy to the import's cluster.
  # The cluster reaches the peer's link gateways with the workload
  # certificate of the outbound group, the SNI name of the import, and trusts
  # only the peer's CA bundle and the SPIFFE ID of the peer's inbound group.
  envoy_outbound = merge({
    node = {
      id      = "${runtime_env("NORCA_ALLOC_ID")}-${runtime_env("NORCA_TASK_NAME")}"
      cluster = var.outbound_service
    }
    static_resources = {
      listeners = concat([
        for r in local.import_routes : {
          name    = r.local_name
          address = { socket_address = { address = "127.0.0.1", port_value = r.port } }
          filter_chains = [{
            filters = [{
              name = "envoy.filters.network.tcp_proxy"
              typed_config = {
                "@type"      = "type.googleapis.com/envoy.extensions.filters.network.tcp_proxy.v3.TcpProxy"
                stat_prefix  = "import_${r.peer}_${r.service}"
                cluster      = "import_${r.peer}_${r.service}"
                idle_timeout = local.link_idle_timeout
                # A gateway that refuses the connection or the handshake
                # between two health checks: the link tries another one.
                max_connect_attempts = r.connect_attempts
              }
            }]
          }]
        }
      ], local.envoy_metrics_listeners)
      clusters = concat([
        for r in local.import_routes : {
          # The bridge network is IPv4 only: a name's AAAA records would be
          # gateways no link reaches (the rule addresses_ipv4 refuses IPv6
          # addresses).
          name              = "import_${r.peer}_${r.service}"
          type              = "STRICT_DNS"
          dns_lookup_family = "V4_ONLY"
          connect_timeout   = "5s"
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
                tls_certificate_sds_secret_configs = local.envoy_cert_sds
                # The peer's inbound group: its CA bundle and its SPIFFE ID.
                combined_validation_context = local.envoy_peer_validation[r.peer].outbound
              }
            }
          }
        }
      ], local.envoy_metrics_clusters)
    }
  }, local.envoy_admin)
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
      links = length(var.exports)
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
        # The link listener: its workload certificate (mode app) is the one
        # the peers verify, and its name is the source of this region's
        # intentions to the exported services.
        { name = var.service_name, port = "link", mtls = "app", upstreams = [] },
        # The way into the mesh: Norca injects the sidecar, which listens on
        # the local port of each export and calls the service with mesh
        # mTLS. Nothing listens on the service's own port; it registers on
        # the port of its sidecar.
        {
          name = var.inbound_mesh_service
          port = tostring(local.inbound_mesh_port)
          mtls = "sidecar"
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

      envoy = local.envoy_inbound
      peers = local.inbound_peers
    }

    outbound = {
      links = length(var.imports)
      count = var.outbound_count

      # No link port on the node: the local ports of the imports are
      # listeners of the link Envoy inside the network namespace, reached
      # only through the sidecars of the import services.
      ports = local.metrics_ports.outbound

      services = concat(
        [
          # The client certificate of the links (mode app): the peers admit
          # the SPIFFE ID of this group. Nothing listens on its port, which
          # is not published either; the service is there for the identity.
          { name = var.outbound_service, port = tostring(local.outbound_app_port), mtls = "app", upstreams = [] },
        ],
        # One service per import: Norca injects its sidecar, which accepts
        # the mesh clients with mesh mTLS and forwards to the import's local
        # port.
        [for r in local.import_routes : { name = r.local_name, port = tostring(r.port), mtls = "sidecar", upstreams = [] }],
      )

      metrics_service = "${var.outbound_service}-metrics"

      envoy = local.envoy_outbound
      peers = local.outbound_peers
    }
  }

  # A direction is a group only with links in it.
  groups = { for d, g in local.directions : d => g if g.links > 0 }
}

# The own region is a part of every SNI name, as a peer region's key is: at
# most 63 characters, so that an SNI name stays under 255 bytes, and not
# dots only.
check "region_name" {
  condition     = can(regex("^[A-Za-z0-9._-]{1,63}$", rigger.region)) && !can(regex("^\\.+$", rigger.region))
  error_message = "the name of this region is not a region name (letters, digits, '.', '-', '_', at most 63 characters, not dots only): it is a part of the SNI names of the links."
}

check "no_link_to_itself" {
  condition     = !contains([for p in keys(var.peers) : lower(p)], local.region)
  error_message = "peers names the own region: a region links to other regions only."
}
