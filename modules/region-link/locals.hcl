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
  # local directory, and the destination of the template that writes it.
  # Envoy reads it as local.peer_ca_task_file.
  peer_ca_name = { for p in keys(var.peers) : p => "peers/${p}.pem" }
  peer_ca_file = { for p, n in local.peer_ca_name : p => "local/${n}" }

  # The local ports, inside the groups' network namespaces only.
  inbound_mesh_port    = var.local_port_base
  outbound_app_port    = var.local_port_base + 90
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

  # The inbound link Envoy: one listener on the link port, one filter chain
  # per export and peer, chosen by the SNI name. A chain requires a client
  # certificate that chains to its peer's CA bundle and carries the SPIFFE ID
  # of the peer's outbound group, and forwards to the local port of the
  # export, where the sidecar of the inbound mesh service takes the stream
  # into the mesh. A name with no chain is closed: there is no default chain.
  envoy_inbound = {
    # SDS from a file needs the node's id and cluster, as the sidecars set
    # them: the allocation and task, the service.
    node = {
      id      = "${runtime_env("NORCA_ALLOC_ID")}-${runtime_env("NORCA_TASK_NAME")}"
      cluster = var.service_name
    }
    static_resources = {
      listeners = [{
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
                  validation_context = {
                    trusted_ca = { filename = local.peer_ca_task_file[c.peer] }
                    match_typed_subject_alt_names = [{
                      san_type = "URI"
                      matcher  = { exact = local.peer_spiffe_outbound[c.peer] }
                    }]
                  }
                }
              }
            }
            filters = [{
              name = "envoy.filters.network.tcp_proxy"
              typed_config = {
                "@type"     = "type.googleapis.com/envoy.extensions.filters.network.tcp_proxy.v3.TcpProxy"
                stat_prefix = "export_${c.export}_${c.peer}"
                cluster     = "export_${c.export}"
              }
            }]
          }
        ]
      }]
      clusters = [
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
      ]
    }
  }

  # The outbound link Envoy: one listener per import on 127.0.0.1 and the
  # import's local port, where the sidecar of the import's service hands over
  # the streams of the mesh clients, and a TCP proxy to the import's cluster.
  # The cluster reaches the peer's link gateways with the workload
  # certificate of the outbound group, the SNI name of the import, and trusts
  # only the peer's CA bundle and the SPIFFE ID of the peer's inbound group.
  envoy_outbound = {
    node = {
      id      = "${runtime_env("NORCA_ALLOC_ID")}-${runtime_env("NORCA_TASK_NAME")}"
      cluster = var.outbound_service
    }
    static_resources = {
      listeners = [
        for r in local.import_routes : {
          name    = r.local_name
          address = { socket_address = { address = "127.0.0.1", port_value = r.port } }
          filter_chains = [{
            filters = [{
              name = "envoy.filters.network.tcp_proxy"
              typed_config = {
                "@type"     = "type.googleapis.com/envoy.extensions.filters.network.tcp_proxy.v3.TcpProxy"
                stat_prefix = "import_${r.peer}_${r.service}"
                cluster     = "import_${r.peer}_${r.service}"
              }
            }]
          }]
        }
      ]
      clusters = [
        for r in local.import_routes : {
          name              = "import_${r.peer}_${r.service}"
          type              = "STRICT_DNS"
          dns_lookup_family = "V4_PREFERRED"
          connect_timeout   = "5s"
          load_assignment = {
            cluster_name = "import_${r.peer}_${r.service}"
            endpoints = [{
              # host:port, an IPv6 host in brackets.
              lb_endpoints = [
                for a in r.addresses : {
                  endpoint = { address = { socket_address = {
                    address    = trim(regex_replace(a, ":[0-9]+$", ""), "[]")
                    port_value = tonumber(regex(":([0-9]+)$", a)[0])
                  } } }
                }
              ]
            }]
          }
          # A gateway that does not take a connection gets no new links while
          # another one does. The check connects without TLS: the gateway
          # closes a connection without an SNI name, while a TLS check would
          # pass the gateway and open a connection to the exported service.
          health_checks = [{
            timeout                         = "5s"
            interval                        = "10s"
            unhealthy_threshold             = 2
            healthy_threshold               = 1
            tcp_health_check                = {}
            transport_socket_match_criteria = { health_check = "tcp" }
          }]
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
                validation_context = {
                  trusted_ca = { filename = local.peer_ca_task_file[r.peer] }
                  match_typed_subject_alt_names = [{
                    san_type = "URI"
                    matcher  = { exact = local.peer_spiffe_inbound[r.peer] }
                  }]
                }
              }
            }
          }
        }
      ]
    }
  }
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
