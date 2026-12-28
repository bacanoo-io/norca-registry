# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The task that creates the buckets runs in a container of its own: 127.0.0.1
# is that container there, never the store.

test "buckets" {
  values = {
    buckets = ["norca-backup", "forgejo"]
  }

  assert {
    condition     = length(split("s3=\"http://$NORCA_ADDR_s3\"", resource.job.rustfs.group.rustfs.task["create-buckets"].template.data)) == 2
    error_message = "the task reaches the store on the address of its port on the node"
  }

  assert {
    condition     = length(split("127.0.0.1", resource.job.rustfs.group.rustfs.task["create-buckets"].template.data)) == 1
    error_message = "the task never asks its own container for the store"
  }

  assert {
    condition     = length(split("for bucket in norca-backup forgejo;", resource.job.rustfs.group.rustfs.task["create-buckets"].template.data)) == 2
    error_message = "every bucket is created"
  }
}
