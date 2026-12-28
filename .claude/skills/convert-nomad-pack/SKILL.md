---
name: convert-nomad-pack
description: Use when a Nomad pack (metadata.hcl, variables.hcl, templates/*.nomad.tpl with [[ ]] templates) is to become a module of this registry, or when a module that came from a pack lacks settings, modes, checks or secrets of its software.
argument-hint: "<directory of the pack> [name of the module]"
---

# Converting a Nomad pack into a module

A pack is a hint, not the specification. It shows what one person needed once: often a
single instance, an image without a version, a password in a default. **The
specification of the module is the documentation of the software.** So the work has
three sources: the pack, the documentation of the software, and the settings that only
Norca has. The second and the third are read for every pack, however small or complete
the pack looks.

`AGENTS.md` has the rules of the repository and the checks. Read it first.
[references/mapping.md](references/mapping.md) says what each construct of a pack
becomes, and which traps it holds.
[references/norca-settings.md](references/norca-settings.md) lists the settings of Norca
that a pack does not have. Read both before step 3.

One module at a time: finish the checks of one before you begin the next.

## 1. Read the pack

Read every file: `metadata.hcl` (its `dependency` blocks too), `variables.hcl`, all of
`templates/` (also the files that do not end in `.tpl`), `outputs.tpl`, README,
CHANGELOG. If `nomad-pack` is installed, `nomad-pack render <dir>` shows the jobs it
really gives. Do not install it for this.

Find the license of the pack: in its directory, or at the root of its repository. If
there is none, or you can't see that repository, or it is not MPL-2.0 or a permissive
one, take only facts from it (names, ports, settings), and no text. The module is written anew in every case.

Look in `modules/` for a module of the same software. If there is one, the work is a
new version of it, not a second module.

## 2. Research the software

Find the official site and the source repository of the software. The `url` of the
pack is a start and can be out of date. Search the web when it does not lead there.
Read, for the version that you will pin:

1. **the reference of all settings**: configuration file, environment, command line;
2. **the pages on deployment**: high availability, clustering, scaling, production;
3. security: authentication, TLS, the first administrator;
4. operation: health endpoints, metrics, backup and restore, upgrades;
5. the official image: tags, entrypoint, user, volumes, and what is in it (a check with
   `curl` needs a `curl`);
6. the license of the software and the date of the release.

Use the source code of the software, at the tag of the pinned version, when its
documentation does not answer or contradicts itself: the source wins. Downloads and clones
go to `out/convert-<module>/`. What you know from memory is a question to look up, not an
answer. If a page can't be reached, say so in the inventory. Do not fill the gap with a
guess.

## 3. Write the inventory

Write `out/convert-<module>/inventory.md` (git ignores `out/`) **before the first file of
the module**. It has these parts, all required:

```markdown
# <software> <version>
Sources: <address of every page read>, read on <date>
License of the software: ...   License of the pack: ...
Image: <name:tag>, released on <date>, user <uid>, entrypoint ...

## Modes
| Mode | In the pack | How the instances find each other | Quorum, loss of one | Storage | Needs | In the module |

## Settings
| Setting | Default of the software | In the pack | In the module: variable / fixed value / `settings` / left out | Why |

## Endpoints
| Port or path | For whom | Check, metrics or service | Encrypted, authenticated |

## Norca
| Question of norca-settings.md | set / variable / not used | Why |

## Faults of the pack
| Fault | What the module does |
```

- **Modes:** one row for each way in which the documentation says the software can run:
  a single instance, a primary with replicas, HA with a leader, a cluster, sharded,
  separate roles, an agent on every node. A mode that the module does not get keeps
  its row, with the reason.
- **Settings:** a row for every setting of the groups network, storage, memory and limits,
  security, clustering, logging and telemetry, and for every variable of the pack.
  Other settings can share a row by group.
- **Norca:** a row for every question of `references/norca-settings.md`, from both of its
  tables. The answer comes from what step 2 found: how the software does TLS, what it
  loses with its node, whether its instances are equal.

What becomes a variable: what differs between two installations, or what an
administrator must decide. What follows from the module (paths, ports inside the
container, the names of peers) is set by the module and refused elsewhere. All the
rest is reachable through one map (`settings`, `extra_config` or `extra_env`), so that
nobody must wait for a new version of the module.

## 4. Decide the shape

- **`mode`** is a variable with `one_of` when there is more than one mode, and `single` is
  the default. Build a single instance, and the replicated mode that the documentation
  recommends for production. `modules/openobserve` and `modules/rustfs` show how.
- **`count` above one only for instances that know each other**, or that hold no state.
  Else there is no `count`. Several stores behind one name lose data for their users.
- **How peers find each other** follows from the software. If it takes a change of the
  list for a change of the members (most Raft software), the list is fixed (a
  variable), not read from the catalog. `modules/rustfs` shows how such a list places one
  instance on each of its nodes (`set_contains_any` and `distinct_hosts`). When the
  software reads the list again while it runs, put the list in a `variable` resource that a
  template of the task reads, with `change_mode = "noop"`. In the job itself a longer list
  replaces every instance, and the update waits for new members that the old ones do not
  know yet. If it searches by itself (gossip, seeds), use
  `service_addresses(..., { exclude_self = true })`.
- **What belongs to a quorum:** `distinct_hosts`, `update { max_parallel = 1 }`, a
  `disruption` block with `max_unavailable = "1"`, a `rule` that refuses a number of members
  that the documentation advises against, with a variable that allows it for a recovery.
- **A database, a cache or a store that the pack starts in the same job** becomes a
  module of its own (postgres, redis, nats and rustfs exist). The module takes a
  `service_ref` and the path of a secret. Both together are a stack (the skill
  `write-stack`). It stays in the job only if nothing else can
  ever use it.
- **What a change of `mode` does to the data** of an installed release: read it in the
  documentation, and write the way from one mode to the other into the README. If there is
  none, say that too.
- **Checks:** readiness asks the health endpoint of the software. A failed startup check
  and a failed liveness check restart the task. So neither may fail for a reason that a
  restart does not cure: no quorum, a database that is away, data that is still loading.
  Take TCP for them when the health endpoint reports such a state. An `http` check of an
  HTTPS port needs `protocol = "https"`, and `tls_skip_verify = true` when the certificate
  is not for the address.

## 5. Write the module

In this order: `metadata.hcl`, `variables.hcl`, `locals.hcl`, the job, other resources,
`outputs.hcl` (with a `service_ref`), `examples/` (one file for each mode, one with TLS
or authentication when the software has it), `tests/`, `README.md`.

- The functions are those of the page *functions*, not those of Terraform (there is no
  `startswith`: use `regexall` or a `pattern`). `show_if` takes double quotes:
  `"mode == \"cluster\""`. A warning of `validate` is a fault to repair.
- `version = "0.1.0"`, whatever the version of the pack was, and `requires { norca = ">= 0.3.0" }`.
- Every variable has a `ui` block with its tab, as in `modules/redis` and
  `modules/traefik`: the install form is made of it.
- Tests: the defaults; each mode; that no secret is in the job; each `rule` with
  `expect_error`. In an assertion a `dynamic` block is a list (`template[0]`), a single
  static block is an object, and a runtime reference is a placeholder in the `data` of its
  template.
- **README:** what it installs, license and image, prerequisites (volumes, secrets),
  modes, security, backup, variables, checks, limitations (the modes and the settings
  that were left out). It describes the module as it is. The pack, and where the module
  came from, are not in it. They are in the inventory and in your report.
- **Backup:** a scheduled backup is part of the module when the software has a tool or an
  API that writes a consistent copy to another place (`modules/postgres`, a periodic job).
  Else the README has the steps to make a copy and to restore it.
- A row in the table of the README of the repository, and the license note there when the
  software is not under a permissive license.

## 6. Check

Run the commands of `AGENTS.md`: `fmt`, `validate`, `test`, then
`scripts/check-modules.sh`. Then go through the inventory once more:

- every row of *Settings* with a variable has that variable, and the job uses it;
- every mode with "yes" has an example and a test;
- every row of *Norca* with "set" or "variable" is in the job or in a resource;
- every fault of the pack is gone.

Render each example, and read the job as the software will see it: its configuration
file, its arguments, its ports.

## 7. Report

Say: what the module does; the modes and settings beyond the pack; what was left out and
why; the settings of Norca that it uses, and what they need on the clients or the servers; the
faults of the pack; the sources; and which check was done (decoded, accepted
by a server, running). Name the statements that nobody has tried yet. Do not commit,
sign, tag or push without being asked.

## Shortcuts that fail

| Thought | What happens |
| --- | --- |
| "The pack is complete, it has 40 variables" | Many packs declare variables that no template uses, and none says which settings are missing |
| "I know this software" | Names and defaults change between versions. The reference of the pinned version decides |
| "It runs, so the settings of Norca can wait" | Without `secret_access` the task fails at its start. Without `disruption` a drain takes a quorum away |
| "It is a small tool, there is nothing to research" | Then the reading takes two minutes, and the inventory is ten lines |
| "I write the inventory at the end" | Then it describes the module, and no longer shows what it lacks |
| "The same job as the pack first, improvements later" | A later rename of a variable or a volume breaks installations |
