#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0
#
# The checks of the registry (rigger design 7.4), with the rigger program on the
# PATH (RIGGER overrides it): the files are formatted, and every module loads,
# validates, renders its examples and passes its tests. A stack is evaluated
# with each of its examples, so the modules of its lock file are fetched, and
# the modules of its own are checked like the others.
set -euo pipefail

rigger="${RIGGER:-rigger}"
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
shopt -s nullglob

dirs=(modules)
if [ -d stacks ]; then dirs+=(stacks); fi

"$rigger" fmt -check "${dirs[@]}"

# A task of Norca has its environment as NORCA_*, so a NOMAD_ variable is
# empty there: the redis module 0.4.0 wrote the port of its server from
# NOMAD_PORT_db, and Redis refused its configuration.
if grep -rnE --include='*.hcl' '(^|[^A-Za-z0-9_])NOMAD_[A-Z]' "${dirs[@]}"; then
  echo "a module names a NOMAD_ variable: the environment of a task is NORCA_*" >&2
  exit 1
fi

# The first render of a template runs before its Variables are fetched, and
# nomadVar gives nothing then: a sprig_fail in its else branch stops every
# start of the task (redis 0.4.2 with a password never started). The
# template waits for a missing Variable by itself.
if grep -rnE --include='*.hcl' 'nomadVar.*sprig_fail' "${dirs[@]}"; then
  echo "a template fails in the else branch of nomadVar: it would fail on the first render" >&2
  exit 1
fi

for dir in modules/*/ modules/lib/*/ stacks/*/modules/*/; do
  [ -f "$dir/metadata.hcl" ] || continue
  "$rigger" module validate "$dir"
  if [ -d "$dir/tests" ]; then
    "$rigger" module test "$dir"
  fi
done

for dir in stacks/*/; do
  "$rigger" stack validate "$dir"
done
