<!--
SPDX-FileCopyrightText: 2026 Norca contributors
SPDX-License-Identifier: MPL-2.0
-->

# norca-gitops

The GitOps operator of Norca, `norca-gitops` of
[norca-deployer](https://github.com/bacanoo-io/norca-deployer), as one
release. It is the controller of the `gitops.norca.io/Binding` objects: a
Binding names a Git repository (or a published stack of a registry, or the
configuration package of a federation) and the secrets of its credentials
and tokens, and the operator keeps the
cluster as the source says: it follows the branch, plans and applies the
stacks, heals drift, tests, rolls back and notifies, as the GitOps daemon of
norca-deployer does outside the cluster.

| File | Resource |
| --- | --- |
| `binding.kind.hcl` | The `gitops.norca.io/Binding` object kind (`binding_kind_enabled`) |
| `gitops.acl.hcl` | ACL policy bound to the job (`job_acl`), see [What the operator may do](#what-the-operator-may-do) |
| `gitops.norca.hcl` | The job: one instance, or several on different nodes with leader election (`count`, `leader_election`), never on a node the node scaling operator created; the port `http` and the service `norca-gitops` |

## Before

- The namespace of the operator: the namespace of the release,
  `norca-system` for the operator modules of this registry, an operations
  namespace they share. The module expects it and does not create it; create
  it once: `norca namespace apply -description "Norca operators" norca-system`.
  Workbook Bindings (`spec.workbook`) are accepted in `workbook_namespace`
  only, `norca-system` by default.
- The binary on the nodes (`/usr/local/bin/norca-gitops`, built in a
  norca-deployer checkout with `go build -o norca-gitops ./cmd/norca-gitops`),
  or an image (`driver = "docker"`). The build needs
  [bacanoo-io/norca](https://github.com/bacanoo-io/norca) checked out
  beside the deployer (`../norca`): `go.mod` takes the Norca API client and
  the controller SDK from there.
- Nodes without the raw_exec driver: the job keeps off nodes with it unless
  `allow_raw_exec_nodes = true`, and its default driver is `exec`; see
  [operator modules](../../README.md#operator-modules) (review finding JOG-19).
- One operator serves **one region**: the region of the agent it runs on. A
  Binding's `spec.region` is empty or that region.

## What the operator may do

**The operator itself never applies.** With the identity of its job it
writes only the status, the events and the finalizers of the Binding
objects (`write-status`, `write-events`, `manage-finalizers`) and the lease;
the API client it reads the cluster with refuses every request that is not
a GET.
Everything else that changes the cluster (the plans, the applies, the heals,
the marker of the image updates) goes with **the tokens in the Binding's own
secrets** (`tokens`): a stack Binding without a token is `Degraded` ("no
token for stack ..."), and what a Binding may change is what its token may.
There is no status Variable: the status of a Binding is in its object.

The policy bound to the job grants:

| Where | Capabilities |
| --- | --- |
| Objects `gitops.norca.io/Binding` of the served namespaces | `read`, `write-status`, `write-events`, `manage-finalizers` |
| Secrets `gitops/*` of the served namespaces | `read-secret`, **on the path rule only**, never for a whole namespace |
| Objects `rigger.norca.io/Release` | `read` (the drift of a stack's releases) |
| The lease Variable `controller-lease/norca-gitops*` in `lease_namespace` | `list`, `read`, `write` (with leader election) |
| `agent`, `node` | `read` (the region of the local agent) |
| `federation` | `read`, when `namespace` is `*` or `norca-system`: the events of the pointer of the federation, which poll the Binding `federation` at once (its runs read the pointer and the packages with the Binding's token) |
| Namespaces | `list-jobs`, the narrowest capability: a named namespace block needs one of its own so that the namespace stays allowed and, in the lease namespace, the lease Variable is reachable |

With `namespace = "*"` (the default) the Bindings are served in every
namespace. The lease namespace then has a block of its own that repeats the
rules of the Bindings: a block of a namespace by name takes the place of the
`*` block for that namespace. With `namespace = "team-a"` only that
namespace has the Binding rules, and `lease_namespace` only the lease. In
that case:

- the drift checks see only the releases readable in the served namespace
  (Release `read` is granted there only, and the operator lists releases
  with `namespace=*`);
- workbook Bindings are served only when `workbook_namespace` equals
  `namespace`: set it too (`examples/docker.vars.hcl` does), or the
  workbook namespace names a namespace the operator does not serve.

The operator reads no Variable except the lease: the status of a Binding is
in its object, and the marker of the image updates is read with the token
of the Binding.

## A Binding

```hcl
kind      = "gitops.norca.io/Binding"
name      = "shop"
namespace = "team-a"

spec {
  repository {
    url         = "https://git.example.com/team-a/shop.git"
    branch      = "main"
    subpath     = "stack"
    auth_secret = "gitops/shop/repo"
  }

  tokens {
    default = "gitops/shop/token"
  }

  values_secret = "gitops/shop/values"
  key_secret    = "gitops/shop/key"

  webhook {
    secret = "gitops/shop/webhook"
    events = ["push"]
  }

  notifications = [
    { name = "chat", url_secret = "gitops/shared/chat", format = "slack" },
  ]
}
```

A Binding has exactly one source: `repository`, `published` or
`federation`. The kind's schema and rules, and the operator, refuse a secret
that is not below `gitops/<name of the Binding>/` or `gitops/shared/` of the
Binding's own namespace (no `.` or `..` segment).

The `federation` source is the configuration binding of a region in a
federation of regions: it applies the configuration package of the
federation. `trusted_keys` are the PEM public keys the package must be
signed with, and `adopt = true` lets the package take over resources no
release owns. The operator takes it only as the Binding `federation` of
`norca-system`, with `tokens.default` and without `values`, `values_secret`
or `key_secret`. A federation Binding names no region: the operator fills
in none for it and refuses one it names. norca-deployer makes its token, in
`gitops/federation/token` (see the regional mode in the multi-region
documentation of norca-deployer).

### The secrets

The operator reads each secret at every run and keeps none of them, so a
rotated or revoked secret counts from the next run on. The items it reads:

| Secret of the Binding | Items |
| --- | --- |
| `tokens.default`, `tokens.plan`, `tokens.scoped[].secret` | `token`: a Norca token. The runs apply with it; the token of `plan` plans and reads (workbook bindings). |
| `repository.auth_secret` | `token` (an HTTP token of the repository) **or** `ssh_private_key`, and **`allowed_urls`** |
| `notifications[].url_secret` | `url` and **`allowed_urls`** |
| `webhook.secret` | `key`: the key of the signatures of the forge's webhook |
| `key_secret` | `key`: the master key of the `!enc:` values |
| `values_secret` | every item is a value of the variables of the Binding (a name in `values` too is refused) |

**`allowed_urls`** is an item of a repository or notification secret: URL
prefixes, one per line. A credential goes only to a URL with one of them as
its prefix (same scheme and host, the path equal or below at a segment
boundary): `https://git.example.com/team-a` takes
`https://git.example.com/team-a/shop.git`, not
`https://git.example.com/team-a-evil`. **A secret without it is not used.** An HTTP `token` is also sent to the API
of the forge (for Forgejo and Gitea `<base>/api/v1/repos/<owner>/<repo>`, for
github.com `https://api.github.com/...`), so the API URL needs a prefix too,
as in the example below; a secret with an `ssh_private_key` needs only the
prefix of the repository URL.

```shell
norca secret put -namespace team-a gitops/shop/repo \
  token=... allowed_urls=$'https://git.example.com/team-a\nhttps://git.example.com/api/v1/repos/team-a'
norca secret put -namespace team-a gitops/shop/token token=...
norca secret put -namespace team-a gitops/shop/webhook key=...
norca secret put -namespace team-a gitops/shared/chat \
  url=https://chat.example.com/hooks/... allowed_urls=https://chat.example.com/hooks
```

The workbook value forms `@file` and `!env:` are refused by the operator
("not available in the operator; use !enc: or values_secret"): it has
neither files nor an environment of the Binding to read.

## Endpoints

The job has the port `http` (dynamic, or `port` for a static one) and the
service `norca-gitops`; the operator listens there (`-listen`). The
webhook URL names the Binding as `<namespace>.<name>`:
`http://<address of the service>/webhook?binding=team-a.shop`.

The check `/healthz/leader` is for routing only: the standbys fail it by
design, so the group uses `update { health_check = "task_states" }` and an
install or a rolling update with several instances does not wait for them.


| Path | Meaning |
| --- | --- |
| `POST /webhook`, `POST /v1/gitops/webhook` | The webhook of the forges (signed with the `key` of `webhook.secret`); only the leader takes it |
| `GET /healthz` | Alive |
| `GET /healthz/leader` | Passes the leader only: **the check of the service**, so a route that follows the healthy instances of the service reaches the leader |
| `GET /metrics` | The series of the operator |

## Variables

| Variable | Default | Meaning |
| --- | --- | --- |
| `namespace` | `*` | Namespace of the Bindings (`-namespace`), or every namespace. The policy grants this namespace only. |
| `workbook_namespace` | `norca-system` | The only namespace whose Bindings may be workbook bindings (`-workbook-namespace`). |
| `workers` | `2` | Bindings reconciled at once. |
| `resync` | `10m` | Time between two full looks at every Binding. |
| `count` | `1` | Instances of the operator, 1 to 5. More than one run on different nodes, with leader election. |
| `leader_election` | `false` | Run with leader election; always on with more than one instance. |
| `lease_namespace` | `norca-system` | Namespace of the lease Variable (`-lease-namespace`). |
| `allow_file_urls` | `false` | Take Bindings whose repository is a `file://` URL or a local path (`-allow-file-urls`). Off, such a Binding is `Degraded`: with it, every author of a Binding may read the Git repositories on the operator's node (all of the node with `raw_exec`). A lab only. |
| `port` | `0` | Static port of the endpoints; 0 is a dynamic port. |

See [Variables](variables.hcl) for the job settings.

## Several instances

By default the operator is **one instance without leader election**. With
`count = 2` (or more, up to 5) the instances run on different nodes with
`-leader-election`: they share the lease, the Variable
`controller-lease/norca-gitops` in `lease_namespace`, and only the instance
that holds it runs the Bindings. A standby takes the lease over when the
leader stops renewing it. `examples/several-instances.vars.hcl` is this way.
The lease is a Variable the operator writes, not a resource of the release:
uninstalling the release leaves it
(`norca var purge -namespace norca-system controller-lease/norca-gitops`).

## The schema of the kind

The schema of `binding.kind.hcl` is **copied** from
`internal/operator/kind/binding.schema.json` of norca-deployer, commit
`32a35ea` (a module can't reference another repository); the rules and columns are those of `binding.kind.hcl`
there. When the schema changes in norca-deployer, copy it again and raise the
version of the module.

Version 0.2.0 takes the `federation` source: the schema has
`spec.federation`, and the first rule takes exactly one of `repository`,
`published` and `federation`. Its notification events are those of
norca-deployer again (`awaiting-approval` and `rejected`, which 0.1.0
lacked). Its policy reads the federation, so that the operator gets the
events of the pointer. The spec takes `prune_guarded_request` (set by
`norca-deployer gitops sync --object norca-system/federation
--prune-guarded`). The status names what the operator writes of a
federation Binding: the requests no run has ended yet and the ones a run
ended (`syncRequestPending`, `syncRequestServed`,
`pruneGuardedRequestPending`, `pruneGuardedRequestServed`) with what they
were asked for (`syncRequestCommit`, `syncRequestOlderCommit`,
`pruneGuardedRequestObject`) and why one ended without it (`requestEnded`);
the applied package (`lastAppliedDigest`, `lastAppliedObject`, and
`lastAppliedLineage`, the lineage of the config of the federation it was
published in); `older` and `olderCommit` for a package the binding only
planned because it is older than the applied one or of another lineage;
`plannedObject`; and `waits` and `waitSince` for the runs that waited for a
package.

## Install

From the global registry, synced once in the region:

```shell
norca namespace apply -description "Norca operators" norca-system   # once
norca rigger registry sync global
norca operator api -namespace norca-system -X PUT /v1/rigger/install <<'EOF'
{"Release": "norca-gitops", "Registry": "global", "Module": "norca/norca-gitops", "Version": "~> 0.2"}
EOF
norca rigger release status norca-gitops -namespace norca-system
```

From a checkout of this registry:

```shell
norca rigger install <checkout>/modules/norca-gitops -name norca-gitops -namespace norca-system
```

Example values are in [`examples/`](examples): `lab`, `docker` (the operator
in a container for one namespace, the kind left to another release) and
`several-instances`.

## Outputs

Outputs: `job` and `notes`. The kind `gitops.norca.io/Binding` is the
resource `binding`, the ACL policy `gitops`; `binding_kind_enabled` and
`acl_policy_enabled` leave them out. `driver = "raw_exec"` without
`allow_raw_exec_nodes = true` is refused by the rule `raw_exec`. The job ID
is `job_name`; the namespace and the region are the release's.
