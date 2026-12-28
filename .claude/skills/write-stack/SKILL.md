---
name: write-stack
description: Use when several modules are to be installed together as a Rigger stack (stack.hcl, secrets.hcl, part blocks), when an application needs its database, storage, bus or proxy beside it, when a pack with dependencies is converted, or when a stack gets another region or environment.
argument-hint: "<what the stack is to provide> [name of the stack]"
---

# Writing a stack

A stack is the wiring: which releases, in which order, with which secrets, on which
nodes. The settings of one software belong into its module. **What fails in a stack fails
between two modules**, and `rigger stack validate` sees little of it: it starts nothing.
So the wires are written down before the files.

`AGENTS.md` has the rules of the repository. The language is in
`norca-doc/content/docs/rigger/stack-language.md`, a walk-through in
`writing-a-stack.md`. Read both.

## 1. Whose stack is it

| | Published stack | Stack of one's own |
| --- | --- | --- |
| For | anybody who installs it | one organization, its regions and environments |
| Place | `stacks/<name>/` of this repository | the repository of the organization, never this one |
| Has | `metadata.hcl` with a `stack` block, `examples/` | `regions/<region>.vars.hcl`, a `trust` block, one directory per environment |
| Never has | `region`, `namespace`, `regions/`, `values/`, names of nodes or hosts as a default | `metadata.hcl` |

If the task names both (a product, and regions or environments of somebody), write two
stacks: the published one, and one of their own that takes it as a `part` and holds the
values. Put the second one into `out/<name>-site/` and say so in the report. `regions/eu.vars.hcl`
in a published stack would count for everybody who has a region `eu`.

Regions share one directory. Environments in the same cluster do not: the namespace is a
constant of `rigger`, so `prod/` and `test/` are two small stacks with the same part.
`values/<env>.vars.hcl` is enough only when each environment is a cluster of its own.

## 2. Look at the modules

For every software of the stack: is there a module in `modules/`, and does it have the
setting that this stack needs? Read `variables.hcl`, `outputs.hcl`, the README and **the
job**. A module that validates has not always run with the option that you want: follow
that option through the job to the software. The usual fault: a helper task (a hook, a
poststart task) that asks `127.0.0.1` for its server. Without a `network` mode each task of
a group has a network of its own, so it finds nothing there; the address is
`NORCA_ADDR_<port>`.

- The module lacks a setting: the right place is a new version of the module. A stack
  locks published versions only, so until that version is signed, the stack has a module
  of its own in `./modules`. Say it in the report. First look whether the module takes it in
  another way (`extra_env`, `extra_args`, a configuration file). A copy of a whole module for
  one line is right only when the stack does not do its work without that line.
- There is no module: write one. If it serves others too, in `modules/`
  (the skill `convert-nomad-pack` has the steps and the settings of Norca, also when there
  is no pack). Else in `./modules` of the stack.
- A published stack can't reach out of its directory: a module in `./modules` that calls
  `modules/lib/placement` needs a copy of it in the stack.
- A fault in a published module: report it, with file and line. Do not work around it in
  silence.

## 3. Write the inventory

Write `out/stack-<name>/inventory.md` (git ignores `out/`) **before `stack.hcl`**. All
parts are required:

```markdown
## Releases
| Release | Module and version, or ./modules | Why it is there | Holds data |

## Wires
| From | To | Output -> variable | Secret of the connection | Encrypted: how, or why not | Starts without the other? |

## Secrets
| Path | Items | Made by: generated / by hand | Read by | How it is changed |

## Taken on the nodes
| Release | Static ports | Host volumes | Which nodes |

## Regions and environments
| Region or environment | What differs | What crosses it |

## Operation
| Release with data | Backup of what, to where | Restore | What an upgrade can lose |

## Norca
| Question of step 5 | set / variable / not used | Why |
```

*Operation* has a row for every release that holds data. A backup of the database alone
does not bring back an application whose files are on a volume. A row without a backup is
allowed, and it stands in the README under *Limitations*. The secrets have a row too: a
restored database is of no use without the key that encrypts its values.

## 4. Rules between modules

- **Order comes from the values.** A release that reads `module.x.<output>` starts after
  `x` is ready. `depends_on` only where no value flows.
- **Names come from outputs, never as text.** As a part, `postgres` becomes
  `<part>-postgres`, and so do its job and its service. A name written by hand then points to
  nothing, and only the start of the task shows it.
- **Service references:** use the output `service_ref`. The plan checks it. A
  `service_ref()` built in the stack is not checked.
- **Secrets are made before the first release**, in the namespace of the stack. So the
  namespace must exist: a stack with `secrets.hcl` can't make its own namespace.
- **A job reads the secrets of its own namespace only.** A module with another `namespace`
  does not see what `secrets.hcl` made. Services of another namespace need a right too
  (`catalog_namespaces` in traefik). One namespace for the whole stack is the default.
- **`!generate:<name>`** for every password that no person must know. It is made once and
  kept. An item of a secret that a person must give (a certificate, a license key) is not
  in `secrets.hcl`: name it in the prerequisites.
- **The path of a secret stands twice.** The label of a `secret` block is a literal, so
  `secrets.hcl` can't read a local. Keep the paths for the modules in one local, with a comment
  that names `secrets.hcl`, and compare the two.
- **Two releases that name each other are a cycle**: the proxy needs the service of the
  application, the application the entry point and the backend of the proxy. What the stack
  itself decides (names of entry points) is a local that both read. What needs both (an
  intention) is a release of its own after them.
- **Outputs of a part** are `stack.<part>.<output>`.
- **`rigger` takes constants only.** No variable gives the name, the region or the
  namespace. Two environments in one cluster are two namespaces, and two sets of static
  ports and host volumes.
- **`enabled = false` does not uninstall.** The outputs become null: read them under the
  same condition.
- **The label of a release is its identity.** Another label is a new release, with empty
  data. Choose names that need no change.
- **Versions:** a module at `0.x` raises the minor version when it breaks something:
  `~> 0.5.0`, not `~> 0.5`.
- **A region is a cluster of its own.** A stack is applied once in each region, with other
  generated passwords and other data. Nothing is copied between regions unless the
  software does it, over a link (`modules/region-link`). Two regions with one host name are
  two applications behind one name: say what the DNS must do, or give each a name.

## 5. Norca: go through every row

| Question | Setting |
| --- | --- |
| Is every wire encrypted? | `mtls` or TLS options of the modules, on both sides. The Raft or replication traffic too |
| Who may talk to whom? | `network_policy` or `intention` in a module of the stack, as an option, off by default. Not for a group on the host network |
| Which release may take how much? | a `quota` on the namespace. It belongs to the organization, not to a published stack |
| Where does each release run? | one variable for the node pool of the data, one for the edge, passed on to `node_pool` of the modules. `separate` between two stores that replace each other |
| How is it reached? | one entry for all of it: `traefik` (tags of the service), with certificates from a secret or `norca-acme`, names from `norca-dns`. The entry has limits of its own: Traefik ends a request after 60 seconds, body included, and `traefik` 0.4.2 has no setting for it, so ask how long the longest upload takes |
| Who sees that it is broken? | `metrics_enabled` of each module, so that `otel-collector` finds it. The collector itself is not part of an application stack |
| Where do backups go? | a store outside the nodes of the data. In the same region it does not survive the region |
| What must hold when an install fails? | `atomic`, `timeout` (longer than the slowest start of the release) |
| Who applies it? | by hand with `norca rigger stack`, or a GitOps binding with `${region}` in the stack of the organization |
| Which source is trusted? | `trust` with `require_signature = true`, in the stack of the organization. It refuses a part from a directory, so it comes when the stack is published |

The questions on one job (check roles, `disruption`, `preemptible`, `scaling`) are in
`.claude/skills/convert-nomad-pack/references/norca-settings.md`. They count for each module
in `./modules`.

## 6. Write the stack

`stack.hcl`, `variables.hcl` (only what an installer must decide, with `ui`), `locals.hcl`
(paths of secrets for the modules, names), `secrets.hcl`, `outputs.hcl` (the address, a `service_ref`, the
paths of the secrets that a person needs), `metadata.hcl` and `examples/` when it is
published, `README.md`.

- A variable of a module is not passed on only because it exists. Pass on sizes, volumes,
  names, node pools and what the inventory has under *what differs*.
- An example has invented names (`git.example.com`): one small, one like production.
- README: what it installs, a picture or table of the wires, prerequisites **in the order in
  which they are done** (namespace, volumes, secrets by hand), install, upgrade, backup and
  restore of every release with data, removal and what it leaves behind, limitations.
- In this repository: a row in the README, in the section *Stacks* (make it if it is not
  there), and `version = "0.1.0"`.

## 7. Check

```shell
rigger fmt stacks/<name>
rigger stack sync stacks/<name>        # writes rigger.lock.hcl, from the published versions
rigger stack validate stacks/<name>    # each example, each region
rigger stack render stacks/<name> -f stacks/<name>/examples/<file>.vars.hcl
rigger module test stacks/<name>/modules/<module>
scripts/check-modules.sh
```

`validate` evaluates a stack without a `region` in `global` too. A variable that only
`regions/` sets has no value there: give one with `--var`.

In a test of a module the function `service_ref()` does not exist. The value is an object with
all its attributes: `service`, `namespace`, `region`, `min`, `datacenters`, `shared`. Then read the rendered jobs along the inventory:

- each wire: the consumer has the address, the port, the user and the secret path of the
  provider, and `secret_access` covers that path;
- each static port and host volume is taken once on a node;
- the same stack as a part of another one (`part "x" { source = "../<name>" }` in `out/`):
  no name points to a release without the prefix.

Nobody has tried a stack until it ran: the first start, a second apply that changes
nothing, one backup and one restore. Write into the report which of them was done, and do
not start a cluster for it without being asked.

## 8. Report

The releases and wires, what the user must prepare, the rows of *Operation* without a
backup, what is not encrypted, the faults of modules, what differs between regions, and
what nobody has tried. Do not commit, sign, tag or push without being asked.
