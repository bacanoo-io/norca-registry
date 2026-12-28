# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The task that creates the admin runs in a container of its own: 127.0.0.1 is
# that container there, never Forgejo.

test "admin" {
  assert {
    condition     = length(split("http://$NORCA_ADDR_http/api/healthz", join("\n", [for t in resource.job.forgejo.group.forgejo.task["create-admin"].template : t.data]))) == 2
    error_message = "the task waits for Forgejo on the address of its port on the node"
  }

  assert {
    condition     = length(split("127.0.0.1", join("\n", [for t in resource.job.forgejo.group.forgejo.task["create-admin"].template : t.data]))) == 1
    error_message = "the task never asks its own container for Forgejo"
  }
}

test "admin_https" {
  values = {
    https_enabled = true
  }

  assert {
    condition     = length(split("https://$NORCA_ADDR_http/api/healthz", join("\n", [for t in resource.job.forgejo.group.forgejo.task["create-admin"].template : t.data]))) == 2
    error_message = "with HTTPS the task asks with HTTPS"
  }
}
