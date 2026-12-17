# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The link job of the region, in the namespace of the release. Each
# direction is a group of its own, so each has its own workload identity:
# spiffe://<trust domain>/ns/<namespace>/job/<job>/group/<group>.
job "region-link" {
  id          = var.job_name
  name        = var.job_name
  region      = rigger.region
  datacenters = module.placement.datacenters
  node_pool   = module.placement.node_pool
  type        = "service"

  dynamic "constraint" {
    for_each = module.placement.constraints

    content {
      attribute = constraint.value.attribute
      operator  = constraint.value.operator
      value     = constraint.value.value
    }
  }

  # The exports: the link Envoy accepts the peers' links on the link port
  # and hands each stream to the sidecar of the inbound mesh service, whose
  # upstreams are the exported local services. The intentions of this region
  # (service_name -> the exported service) decide what the link reaches.
  dynamic "group" {
    for_each = length(var.exports) > 0 ? ["inbound"] : []
    labels   = [group.value]

    content {
      count = var.inbound_count

      # The link port is the only port on the node. The local ports of the
      # exports are listeners of the sidecar inside the network namespace.
      network {
        mode = "bridge"

        port "link" {
          static       = var.port
          to           = var.port
          host_network = var.host_network == "" ? null : var.host_network
        }
      }

      dynamic "constraint" {
        for_each = var.distinct_hosts ? [1] : []

        content {
          operator = "distinct_hosts"
          value    = "true"
        }
      }

      # The link listener: its workload certificate (mode app) is the one
      # the peers verify, and its name is the source of this region's
      # intentions to the exported services.
      service {
        name     = var.service_name
        port     = "link"
        provider = "nomad"

        mtls {
          mode = "app"
        }
      }

      # The way into the mesh: Norca injects the sidecar, which listens on
      # the local port of each export and calls the service with mesh mTLS.
      # Nothing listens on the service's own port; it registers on the port
      # of its sidecar.
      service {
        name     = var.inbound_mesh_service
        port     = tostring(local.inbound_mesh_port)
        provider = "nomad"

        mtls {
          mode = "sidecar"

          dynamic "upstream" {
            for_each = var.exports
            labels   = ["export-${upstream.value.name}"]

            content {
              service    = upstream.value.service
              namespace  = upstream.value.namespace != "" ? upstream.value.namespace : rigger.namespace
              local_port = local.export_upstream_port[upstream.value.name]
            }
          }
        }
      }

      task "link" {
        kind   = "region-link:inbound"
        driver = var.envoy_driver

        config {
          image   = local.container ? local.envoy_image : null
          command = local.container ? null : var.envoy_binary
          args    = ["-c", "${local.envoy_dir}/inbound.json", "-l", local.envoy_level, "--disable-hot-restart"]
        }

        # Only Norca clients write the mTLS files the task reads.
        constraint {
          attribute = runtime("attr.norca.version")
          operator  = "is_set"
        }

        shutdown_delay = "5s"

        logs {
          max_files     = 2
          max_file_size = 2
        }

        resources {
          cpu    = var.envoy_resources.cpu
          memory = var.envoy_resources.memory
        }

        template {
          destination = "local/envoy/inbound.json"
          data        = jsonencode(local.envoy_inbound)
        }

        template {
          destination = "local/envoy/sds-cert.json"
          data        = jsonencode(local.envoy_sds_cert)
        }

        # The CA bundle of each peer an export names, public, as the values
        # give it.
        dynamic "template" {
          for_each = local.inbound_peers

          content {
            destination = "local/peers/${template.value}.pem"
            data        = var.peers[template.value].ca_bundle
          }
        }
      }
    }
  }
}
