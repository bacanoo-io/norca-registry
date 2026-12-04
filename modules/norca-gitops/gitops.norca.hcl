# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# norca-gitops, the operator of the GitOps bindings.
job "gitops" {
  id          = var.job_name
  name        = var.job_name
  type        = "service"
  region      = rigger.region
  datacenters = var.datacenters
  node_pool   = var.node_pool

  # Never on a node the node scaling operator created: such a node can be
  # removed under it.
  constraint {
    attribute = runtime("meta.norca.instance")
    operator  = "is_not_set"
  }

  # Never on a node with the raw_exec driver (review finding JOG-19): a
  # raw_exec task or alloc-node-exec there runs as the user of the agent and
  # reads the secrets of every allocation of the node, the identity token of
  # this job and its bound ACL policies among them (allow_raw_exec_nodes).
  dynamic "constraint" {
    for_each = var.allow_raw_exec_nodes ? [] : [1]

    content {
      attribute = runtime("attr.driver.raw_exec")
      operator  = "is_not_set"
    }
  }

  group "gitops" {
    # One instance by default: a Binding is run by one instance at a time;
    # one that changes while the instance is away is run by the next one.
    # Several instances run with leader election (locals.hcl), so there is
    # still one runner, and a standby takes over within the lease.
    count = var.count

    # The instances on different nodes: one node going does not take the
    # operator with it.
    dynamic "constraint" {
      for_each = var.count > 1 ? [1] : []

      content {
        operator = "distinct_hosts"
        value    = "true"
      }
    }

    # The leader-only check below is for routing, not for the health of an
    # allocation: every standby fails it by design (503), so waiting for
    # checks would never see the deployment healthy and an install or a
    # rolling update with count > 1 would stall. The task state decides.
    update {
      health_check = "task_states"
    }

    network {
      # The endpoints of the operator: the webhook of the forges, the
      # health checks and the metrics.
      port "http" {
        static = var.port > 0 ? var.port : null
      }
    }

    # Only the leader passes the check: a route that follows the healthy
    # instances of the service reaches the leader, which takes the webhooks.
    service {
      name     = var.job_name
      port     = "http"
      provider = "nomad"

      check {
        type     = "http"
        path     = "/healthz/leader"
        interval = "10s"
        timeout  = "2s"
      }
    }

    task "gitops" {
      driver = var.driver

      config {
        run_for = local.mock ? "87600h" : null
        image   = local.docker ? var.image : null
        ports   = local.docker ? ["http"] : null
        command = local.mock || local.docker ? null : var.binary
        args    = local.mock ? null : local.args
      }

      # The operator calls the API on the task API socket with its workload
      # identity; the ACL policy of the module is bound to this job.
      identity {
        env = true
      }

      env {
        NORCA_ADDR = "unix://${runtime_env("NORCA_SECRETS_DIR")}/api.sock"
      }

      resources {
        cpu    = var.cpu
        memory = var.memory
      }
    }
  }
}
