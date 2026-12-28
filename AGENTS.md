<!--
SPDX-FileCopyrightText: 2026 Norca contributors
SPDX-License-Identifier: MPL-2.0
-->

# Norca registry: facts for agents

This repository holds the modules of the public registry of Norca: HCL files, no
program. [README.md](README.md) is the source of truth for the layout, the versions,
the releases and the rules for contributions. This file says what an agent needs
beside it.

## Where to look

| Question | Place |
| --- | --- |
| How a module is written | [Writing a module](https://bacanoo-io.github.io/norca-doc/docs/rigger/writing-a-module/), [module language](https://bacanoo-io.github.io/norca-doc/docs/rigger/module-language/), [functions](https://bacanoo-io.github.io/norca-doc/docs/rigger/expressions-and-functions/) |
| What a job may hold | [Job specification](https://bacanoo-io.github.io/norca-doc/docs/job-specification/), and `norca/jobspec2` and `norca/api` in the sources of Norca |
| How a stack is written | [Writing a stack](https://bacanoo-io.github.io/norca-doc/docs/rigger/writing-a-stack/), [stack language](https://bacanoo-io.github.io/norca-doc/docs/rigger/stack-language/) |
| A small module to copy the style from | `modules/redis` |
| A module with a single and a cluster mode | `modules/openobserve`, `modules/nats`, `modules/rustfs` |
| Secrets, TLS, a job that runs once | `modules/postgres`, `modules/forgejo` |
| What Norca adds to a job (secrets, mTLS, check roles, disruption budget, autoscaling ...) | `.claude/skills/convert-nomad-pack/references/norca-settings.md`, useful for a new module too |
| Turning a Nomad pack into a module | the skill `.claude/skills/convert-nomad-pack/SKILL.md`; read it before the first file, whatever agent you are |
| Installing several modules together | the skill `.claude/skills/write-stack/SKILL.md`, in the same way |

A checkout of Norca is usually beside this one (`../norca`), and one of the
documentation in `../norca-doc` (`content/docs`). They are newer than the published
pages.

## Checks

Build `rigger` from the main branch of Norca. An old program does not know the newest
job fields. The build uses the fork of a dependency that the checkout names, so build
it there:

```shell
(cd ../norca/rigger/cli && GOWORK=off go build -o ~/bin/rigger ./cmd/rigger)

rigger fmt modules/<module>              # write the format
rigger module validate modules/<module>  # the defaults and every example
rigger module test modules/<module>
rigger module render modules/<module> -f modules/<module>/examples/<file>.vars.hcl
scripts/check-modules.sh                 # everything the CI checks, some seconds
```

`rigger module validate` decodes a job, but it does not ask a server. A server
refuses more (`scripts/check-modules-server.sh`, with a test cluster). Neither
starts the software. Say in your report which of the three was done: decoded, accepted
by a server, or running.

## Rules that are easy to break

- **A module without a new version can't change.** Every file of a module is in its
  signed digest, the README and the examples too. Raise `version` in `metadata.hcl`,
  and change the row in the table of the README of the repository.
- **Never edit or delete `.rigger-signatures/`**, never move a tag, never make or look
  for a signing key. A maintainer signs and publishes (`rigger module publish`).
- **No secret in a variable of a job.** Use a path in the secret store, or a
  `sensitive` variable that only a Variable resource takes. No password as a default.
- **The environment of a task is `NORCA_*`.** `NOMAD_*` does not exist there. The
  template functions `nomadVar` and `nomadService`, the provider name
  `provider = "nomad"` and the Variable path `nomad/jobs/<job>` do have the old name.
- **`provider = "nomad"` is written in every `service`.** The default is `consul`.
- Software is referenced, never copied into the repository: an image or an archive with
  a fixed version that is at least two weeks old. Its license is in the README of the
  module and in `license` of `metadata.hcl`.
- No code and no text from releases under the Business Source License (Nomad from
  1.6.6, Consul from 1.16.5, every such release of Vault), not in other words either.
- `git commit -s`. New files have the SPDX header, except where the format has no
  place for it (`REUSE.toml` covers those).
