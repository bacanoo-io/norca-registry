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

  # Two groups, one per direction, written from local.groups: a group exists
  # only with links in it.
  #
  # inbound, the exports: the link Envoy accepts the peers' links on the
  # link port and hands each stream to the sidecar of the inbound mesh
  # service, whose upstreams are the exported local services. The
  # intentions of this region (service_name -> the exported service) decide
  # what the link reaches.
  #
  # outbound, the imports: each is a local service whose sidecar takes the
  # mesh clients' streams (their upstream names the service) and hands them
  # to the link Envoy on the import's local port; the Envoy carries them
  # over mTLS to the peer's link gateways. The intentions of this region (a
  # client -> the import's local name) decide who reaches an import.
  dynamic "group" {
    for_each = local.groups
    labels   = [group.key]

    content {
      count = group.value.count

      network {
        mode = "bridge"

        dynamic "port" {
          for_each = group.value.ports
          labels   = [port.key]

          content {
            static       = port.value.static
            to           = port.value.to
            host_network = port.value.host_network
          }
        }
      }

      dynamic "constraint" {
        for_each = var.distinct_hosts ? [1] : []

        content {
          operator = "distinct_hosts"
          value    = "true"
        }
      }

      dynamic "service" {
        for_each = group.value.services

        content {
          name     = service.value.name
          port     = service.value.port
          provider = "nomad"

          mtls {
            mode = service.value.mtls

            dynamic "upstream" {
              for_each = service.value.upstreams
              labels   = [upstream.value.label]

              content {
                service    = upstream.value.service
                namespace  = upstream.value.namespace
                local_port = upstream.value.local_port
              }
            }
          }
        }
      }

      # With metrics_enabled: the metrics listener of the link Envoy, which
      # the collector of the node finds by the tag.
      dynamic "service" {
        for_each = var.metrics_enabled ? [group.value.metrics_service] : []

        content {
          name     = service.value
          port     = "metrics"
          provider = "nomad"
          tags     = ["metrics"]
        }
      }

      # The link Envoy of the direction, with its configuration in
      # local/envoy/<direction>.json.
      task "link" {
        kind   = "region-link:${group.key}"
        driver = var.envoy_driver

        config {
          image   = local.container ? local.envoy_image : null
          command = local.container ? null : var.envoy_binary
          args    = ["-c", "${local.envoy_dir}/${group.key}.json", "-l", local.envoy_level, "--disable-hot-restart"]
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
          destination = "local/envoy/${group.key}.json"
          data        = jsonencode(group.value.envoy)
        }

        template {
          destination = "local/envoy/sds-cert.json"
          data        = jsonencode(local.envoy_sds_cert)
        }

        # For each peer the direction links with: its SDS file (a part of
        # the job) and its CA bundle from the Variable. A new bundle changes
        # only that file (noop: no restart, no signal); Envoy watches the
        # directory.
        dynamic "template" {
          for_each = group.value.peers

          content {
            destination = local.peer_ca_sds_name[template.value]
            data        = jsonencode(local.envoy_peer_ca_secret[template.value])
          }
        }

        dynamic "template" {
          for_each = group.value.peers

          content {
            destination = local.peer_ca_file[template.value]
            data        = local.peer_ca_template[template.value]
            change_mode = "noop"
          }
        }
      }
    }
  }
}
