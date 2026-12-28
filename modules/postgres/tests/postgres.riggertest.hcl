# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# A dump that stopped halfway is never uploaded. The status of a pipe is that
# of gzip, which is content with half a dump, so pg_dumpall notes its
# success beside the pipe.

test "dump" {
  values = {
    dump_enabled = true
  }

  assert {
    condition     = length(split("{ pg_dumpall --clean --if-exists && touch \"$complete\"; } | gzip", join("\n", [for t in resource.job.dump.group.dump.task.dump.template : t.data]))) == 2
    error_message = "the success of pg_dumpall is noted beside the pipe"
  }

  assert {
    condition     = length(split("if [ ! -e \"$complete\" ]; then", join("\n", [for t in resource.job.dump.group.dump.task.dump.template : t.data]))) == 2
    error_message = "without the note the task ends before the dump gets its name"
  }
}
