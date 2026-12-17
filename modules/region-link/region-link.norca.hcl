# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The link job of the region, in the namespace of the release. Each
# direction is a group of its own, so each has its own workload identity:
# spiffe://<trust domain>/ns/<namespace>/job/<job>/group/<group>, and its
# own link identity spiffe://<region>.link/ns/<namespace>/job/<job>/group/<group>.
#
# The job holds what the module's settings fix: the groups, the ports, the
# services, the Envoy bootstrap and a fixed set of templates. The link table
# (which exports, peers and imports) is in the Variables of links.var.hcl,
# which Envoy applies while running: a link change replaces no allocation.
job "region-link" {
  id          = var.job_name
  name        = var.job_name
  region      = rigger.region
  datacenters = module.placement.datacenters
  node_pool   = module.placement.node_pool
  type        = "service"

  # Only clients that write link certificates (mtls { link = true }), the
  # Envoy RBAC file of the intentions and in-place sidecar upstreams
  # advertise this attribute.
  constraint {
    attribute = runtime("attr.norca.mtls.link")
    operator  = "is_set"
  }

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
  # outbound, the imports: each is a local service in mode app on the port
  # imports, where the link Envoy takes the mesh clients' streams (their
  # sidecars' upstream names the service) with mesh mTLS and carries them
  # over the link certificate to the peer's link gateways. The intentions of
  # this region (a client -> the import's local name) decide who reaches an
  # import: the client writes them as the RBAC file the Envoy loads
  # (envoy_rbac).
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
            # The link certificate of the group, for the services that face
            # the peers; null leaves the attribute out of the others.
            link = service.value.link ? true : null
            # The intentions as the client's RBAC file, for the imports.
            envoy_rbac = service.value.rbac ? true : null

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

        # The bootstrap and the SDS files, fixed by the module's settings;
        # then the LDS and CDS files of local/envoy/xds from the Variable of
        # the direction (noop: no restart, no signal; Envoy watches the
        # directory and applies the link table while running).
        dynamic "template" {
          for_each = group.value.files

          content {
            destination = template.value.destination
            data        = template.value.data
            change_mode = template.value.change_mode
          }
        }
      }
    }
  }
}
