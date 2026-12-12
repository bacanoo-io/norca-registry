# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The operator and the raw_exec driver (review finding JOG-19): the rule
# raw_exec refuses driver = raw_exec without allow_raw_exec_nodes.

test "the job keeps off nodes with the raw_exec driver" {
  assert {
    condition     = resource.job.gitops.group.gitops.task.gitops.driver == "exec"
    error_message = "the default driver is exec"
  }

  assert {
    condition = (
      [for c in resource.job.gitops.constraint : c.attribute] ==
      [runtime("meta.norca.instance"), runtime("attr.driver.raw_exec")]
    )
    error_message = "the job is kept off the nodes whose attribute driver.raw_exec is set"
  }
}

test "raw_exec without allow_raw_exec_nodes is refused" {
  values = {
    driver = "raw_exec"
  }

  expect_error = "driver = \"raw_exec\" needs allow_raw_exec_nodes = true"
}

# A repository on the operator's node is read only when the module says so.

test "file:// repositories are refused by default" {
  assert {
    condition     = !contains(resource.job.gitops.group.gitops.task.gitops.config.args, "-allow-file-urls")
    error_message = "the operator gets no -allow-file-urls by default"
  }
}

test "allow_file_urls passes -allow-file-urls" {
  values = {
    allow_file_urls = true
  }

  assert {
    condition     = contains(resource.job.gitops.group.gitops.task.gitops.config.args, "-allow-file-urls")
    error_message = "the operator gets -allow-file-urls"
  }
}

test "a docker task needs an image" {
  values = {
    driver = "docker"
  }

  expect_error = "image is required when driver is docker"
}

# The service: its check passes the leader only, and the operator listens on
# the port of the group network.
# The rules of a policy read as the text the server gets.

test "one instance runs without leader election by default" {
  namespace = "norca-system"

  assert {
    condition     = resource.job.gitops.group.gitops.count == 1
    error_message = "one instance"
  }

  assert {
    condition     = length(resource.job.gitops.group.gitops.constraint) == 0
    error_message = "the group has no constraint"
  }

  assert {
    condition     = resource.job.gitops.group.gitops.update.health_check == "task_states"
    error_message = "a standby fails the leader check: the health of an allocation is its task state"
  }

  assert {
    condition     = resource.job.gitops.group.gitops.service.check.path == "/healthz/leader"
    error_message = "the check of the service passes the leader only"
  }

  assert {
    condition = (
      slice(resource.job.gitops.group.gitops.task.gitops.config.args, 0, 9) == ["-namespace", "*", "-workbook-namespace", "norca-system", "-workers", "2", "-resync", "10m", "-listen"] &&
      resource.job.gitops.group.gitops.task.gitops.config.args[9] == ":${runtime_env("NORCA_PORT_http")}" &&
      slice(resource.job.gitops.group.gitops.task.gitops.config.args, 10, 12) == ["-log-level", "info"]
    )
    error_message = "the flags are those of one instance: no -leader-election, no -lease-namespace"
  }

  assert {
    condition     = resource.policy.gitops.rules == <<-EOT
      namespace "*" {
        capabilities = ["list-jobs"]
        object "rigger.norca.io/Release" {
          capabilities = ["read"]
        }
        object "gitops.norca.io/Binding" {
          capabilities = ["read", "write-status", "write-events", "manage-finalizers"]
        }
        secret "gitops/*" {
          capabilities = ["read-secret"]
        }
      }
      agent {
        policy = "read"
      }
      node {
        policy = "read"
      }
      federation {
        policy = "read"
      }
    EOT
    error_message = "the policy of one instance: the Bindings, read-secret below gitops/ only, the federation read, no lease"
  }
}

test "several instances run on different nodes with leader election" {
  namespace = "norca-system"

  values = {
    count = 2
  }

  assert {
    condition     = resource.job.gitops.group.gitops.count == 2
    error_message = "two instances"
  }

  assert {
    condition     = [for c in resource.job.gitops.group.gitops.constraint : c.operator] == ["distinct_hosts"]
    error_message = "the instances are on different nodes"
  }

  assert {
    condition = (
      slice(resource.job.gitops.group.gitops.task.gitops.config.args, 0, 12) == ["-namespace", "*", "-workbook-namespace", "norca-system", "-workers", "2", "-resync", "10m", "-leader-election", "-lease-namespace", "norca-system", "-listen"] &&
      resource.job.gitops.group.gitops.task.gitops.config.args[12] == ":${runtime_env("NORCA_PORT_http")}" &&
      slice(resource.job.gitops.group.gitops.task.gitops.config.args, 13, 15) == ["-log-level", "info"]
    )
    error_message = "the operator gets -leader-election and the lease namespace"
  }

  # The block of the lease namespace takes the place of the "*" block there:
  # it carries the rules of the Bindings and the lease.
  assert {
    condition     = resource.policy.gitops.rules == <<-EOT
      namespace "*" {
        capabilities = ["list-jobs"]
        object "rigger.norca.io/Release" {
          capabilities = ["read"]
        }
        object "gitops.norca.io/Binding" {
          capabilities = ["read", "write-status", "write-events", "manage-finalizers"]
        }
        secret "gitops/*" {
          capabilities = ["read-secret"]
        }
      }
      namespace "norca-system" {
        capabilities = ["list-jobs"]
        object "rigger.norca.io/Release" {
          capabilities = ["read"]
        }
        object "gitops.norca.io/Binding" {
          capabilities = ["read", "write-status", "write-events", "manage-finalizers"]
        }
        secret "gitops/*" {
          capabilities = ["read-secret"]
        }
        variables {
          path "controller-lease/norca-gitops*" {
            capabilities = ["list", "read", "write"]
          }
        }
      }
      agent {
        policy = "read"
      }
      node {
        policy = "read"
      }
      federation {
        policy = "read"
      }
    EOT
    error_message = "the policy lets the instances read and write the lease, next to the Bindings"
  }
}

test "one namespace is served: the lease block has the lease only" {
  namespace = "norca-system"

  values = {
    namespace       = "team-a"
    leader_election = true
  }

  assert {
    condition     = resource.job.gitops.group.gitops.count == 1
    error_message = "one instance"
  }

  assert {
    condition = (
      slice(resource.job.gitops.group.gitops.task.gitops.config.args, 0, 12) == ["-namespace", "team-a", "-workbook-namespace", "norca-system", "-workers", "2", "-resync", "10m", "-leader-election", "-lease-namespace", "norca-system", "-listen"] &&
      resource.job.gitops.group.gitops.task.gitops.config.args[12] == ":${runtime_env("NORCA_PORT_http")}" &&
      slice(resource.job.gitops.group.gitops.task.gitops.config.args, 13, 15) == ["-log-level", "info"]
    )
    error_message = "the operator serves team-a, the lease is in norca-system"
  }

  assert {
    condition     = resource.policy.gitops.rules == <<-EOT
      namespace "team-a" {
        capabilities = ["list-jobs"]
        object "rigger.norca.io/Release" {
          capabilities = ["read"]
        }
        object "gitops.norca.io/Binding" {
          capabilities = ["read", "write-status", "write-events", "manage-finalizers"]
        }
        secret "gitops/*" {
          capabilities = ["read-secret"]
        }
      }
      namespace "norca-system" {
        capabilities = ["list-jobs"]
        variables {
          path "controller-lease/norca-gitops*" {
            capabilities = ["list", "read", "write"]
          }
        }
      }
      agent {
        policy = "read"
      }
      node {
        policy = "read"
      }
    EOT
    error_message = "team-a has the rules of the Bindings, norca-system the lease and nothing else; no federation read, as the operator does not serve norca-system"
  }

  # The operator never reads the secrets of a whole namespace.
  assert {
    condition     = length(regexall("read-secret", resource.policy.gitops.rules)) == 1
    error_message = "read-secret is granted once, on the path gitops/*"
  }
}

# The kind takes the three sources of the Binding of norca-deployer,
# exactly one of them: a federation source is the configuration package of
# the federation, checked against its trusted keys.

test "the kind takes a federation source" {
  assert {
    condition     = jsondecode(resource.kind.binding.schema).properties.spec.properties.federation.required == ["trusted_keys"]
    error_message = "spec.federation requires trusted_keys"
  }

  assert {
    condition     = resource.kind.binding.rule[0].expression == "[has(self.spec.repository), has(self.spec.published), has(self.spec.federation)].filter(s, s).size() == 1"
    error_message = "the first rule takes exactly one of repository, published and federation"
  }
}

test "a static port is the port of the group network" {
  values = {
    port = 8085
  }

  assert {
    condition     = resource.job.gitops.group.gitops.network.port.http.static == 8085
    error_message = "the port http is static"
  }
}
