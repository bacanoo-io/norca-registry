<!--
SPDX-FileCopyrightText: 2026 Norca contributors
SPDX-License-Identifier: MPL-2.0
-->

# nats

A NATS cluster for the applications of one Norca region. In a multi-cloud
setup (one Norca region per cloud, a VPN between them) the module is deployed
once per region; the gateways join the regional clusters into a **NATS
supercluster**, JetStream keeps durable streams, and leaf nodes can attach
edge sites.

The event stream of Norca is not on this NATS: the servers publish it on
their own system bus. Nothing in Norca reads from this cluster, so a NATS
outage does not affect scheduling or deployments.

## What it deploys

**Job `nats`** (name: `job_name`), one group of `count` servers (default 3):

- one server per node (`distinct_hosts`), optionally spread over datacenters
  (one per availability zone) with the fork's `separate` block
  (`separate_scope`, e.g. `${node.datacenter}`);
- **routes** between the servers, discovered through the `<job>-cluster`
  service with Nomad native service discovery (`nomadService` in the
  configuration template). The service is a group service, so it is
  registered before the tasks start and the servers find each other on their
  first start; a change of the members is applied with `SIGHUP` (reload);
- **JetStream** with a persistent store (see [Storage](#storage));
- **gateway** listener and the list of remote gateways (`gateway_enabled`,
  `remote_gateways`);
- **TLS** on the client, route, gateway and leaf node ports and **client
  authentication** (token, NKeys, or a raw accounts/operator snippet), both
  from a Variable, never inline in the jobspec; or **users in accounts** with
  subject permissions and their passwords in the built-in secret store
  (`auth_mode = "userpass"`, see [Users and accounts](#users-and-accounts-auth_mode--userpass));
- monitoring port with the fork's **health check roles** on the client
  service: `startup` (`/healthz?js-enabled-only=true`, restarts the server if
  it does not come up within `startup_timeout`), `readiness` (`/healthz`:
  JetStream current; deployments and migrations wait for it) and `liveness`
  (restarts a hung server);
- a **`disruption { max_unavailable = 1 }`** block (fork feature): drains and
  evictions take down one server at a time, so the JetStream Raft groups keep
  their majority. Rolling updates (`update`) and migrations (`migrate`) also
  go one server at a time and wait for readiness;
- lame duck shutdown (`kill_signal = "SIGUSR2"`): a stopping server moves its
  clients to the others first.

Services (native provider): `<job>` (clients, with the checks),
`<job>-cluster` (routes, no checks, so not-ready peers are found too),
`<job>-gateway`, `<job>-monitor`, `<job>-leafnode`.

Server names are `<cluster_name>-<alloc index>` (stable across reschedules,
unique in the supercluster); the cluster name, which is also the gateway
name, defaults to the Norca region (`NORCA_REGION`).

## Drivers

| `driver` | Server | Notes |
|---|---|---|
| `docker` (default) | official `nats` image (`image`, default `nats:2.15.0`, Apache-2.0) | ports mapped on the node's address |
| `raw_exec` | `binary` on the node, or downloaded with `artifact_url` | no isolation; binds to the node address of `host_network`; host volumes cannot be mounted, use `storage = "path"` |
| `exec` | as `raw_exec`, in the exec chroot (`binary` relative to the task directory with `artifact_url`) | needs a root client |

With `artifact_url`, e.g.

```
-var driver=exec \
-var artifact_url=https://github.com/nats-io/nats-server/releases/download/v2.15.0/nats-server-v2.15.0-linux-amd64.tar.gz \
-var artifact_checksum=sha256:<sha256 of the archive> \
-var binary=local/nats-server-v2.15.0-linux-amd64/nats-server
```

## Storage

| `storage` | Where | Trade-offs |
|---|---|---|
| `ephemeral_disk` (default) | `alloc/data`, `ephemeral_disk { sticky = true, migrate = true, size = ephemeral_disk_size }` | Nothing to prepare on the nodes. Data survives restarts and in-place replacement on the same node; on a reschedule to another node it is copied only if the old node is reachable. A lost node loses its copy, so use replicated (R3) streams; the replacement server catches up from its peers. Disk size is not enforced as a hard limit: keep `jetstream_max_file` below `ephemeral_disk_size`. |
| `host_volume` | client host volume `host_volume` (docker, exec), subdirectory per server name | Survives everything a node survives; the servers are tied to nodes that have the volume (the scheduler only places them there). Configure the volume on the clients: `client { host_volume "nats" { path = "/srv/nats" } }`. |
| `path` | `store_path` on the node (raw_exec), subdirectory per server name | Like a host volume, without mounting; the directory must exist and be writable by the task user. |

Size the store with `jetstream_max_file` / `jetstream_max_memory`. A server
that moves to another node with an empty store keeps its name and catches up
from the other replicas; a server that disappears for good stays an offline
peer until it is removed (`nats server raft peer-remove <name>`).

### Placement and tuning over datacenters

- Every server carries the placement tag `dc:<datacenter>` (its Norca
  datacenter) and the tags of `jetstream_server_tags`. With
  `jetstream_unique_tag = "dc"` JetStream puts the replicas of every stream on
  servers of different datacenters, also when there are more servers than
  datacenters (the `separate` rule only spreads the servers). A stream with
  more replicas than datacenters can't be placed then.
- `cluster_compression = "s2_auto"` compresses the routes by their round trip
  time: little or none inside a datacenter, more between datacenters.
- `cluster_pool_size` (route connections per server pair) must be the same on
  all servers; the default (3) fits most clusters.
- `jetstream_sync_interval` (default 2m) and `jetstream_max_outstanding_catchup`
  are left to the server unless set; with R3 streams the replicas protect the
  writes that are not synced yet, `always` is only for single-replica data
  that must survive a power loss.

## Secrets: TLS and client authentication

The servers read a Variable, by default `nomad/jobs/<job>`, which the job
reads with its workload identity without any ACL policy
(`secrets_variable` changes the path, then bind a policy that allows reading
it). The task does not start until the Variable exists when TLS or
authentication is enabled.

| Item | Used with |
|---|---|
| `tls_ca`, `tls_cert`, `tls_key` | `tls_enabled = true`. The certificate must be valid for server and client authentication (routes and gateways verify each other, mutual TLS) and carry the addresses or names the clients use. |
| `client_token` | `auth_mode = "token"` (plain or a bcrypt hash made with `nats server passwd`; any characters, quoted for the NATS configuration parser) |
| `client_nkeys` | `auth_mode = "nkey"`: public user NKeys (`U...`), comma or newline separated |
| `auth_config` | `auth_mode = "config"`: a raw configuration snippet, e.g. `accounts { ... }` or the `operator`/`system_account`/`resolver` lines of `nsc generate config` for JWT credentials (enable JetStream for the accounts that need it) |

`auth_mode = "userpass"` reads no Variable item: its passwords are in the
secret store, see below (TLS still comes from the Variable).

```
norca var put nomad/jobs/nats \
  tls_ca=@ca.pem tls_cert=@server.pem tls_key=@server-key.pem \
  client_token=<token>
```

Changes of the Variable are applied with a reload (`SIGHUP`). TLS is off by
default so the module runs on a development agent; across clouds turn it on
(the VPN encrypts the traffic, TLS also authenticates the routes and
gateways). `tls_verify_clients` additionally requires client certificates.
The cluster and gateway ports have no password: keep them reachable only on
the VPN (`host_network`) and use TLS.

## Users and accounts (`auth_mode = "userpass"`)

User names, accounts and permissions are module variables; **passwords never
are**: each user's password is the item `password` of the secret
`<users_secret_prefix>/<name>` (default `nats/users/<name>`) in the namespace
of the job, read by the servers with `nomadSecret` into their configuration
(`secrets/nats.conf`, mode 0600, the job's `secret_access` grants one path per
user). It may be plain or a bcrypt hash (`nats server passwd`; NATS recognizes
the `$2a$`/`$2b$` prefix), so that the servers need not know the plain
password the clients use.

```hcl
auth_mode = "userpass"
users = [
  # its own account: own subjects, own JetStream streams and KV buckets
  { name = "openobserve", account = "OPENOBSERVE" },
  # the shared account (users_default_account, "APP"), with permissions
  {
    name            = "orders"
    publish_allow   = ["orders.>", "$JS.API.>"]
    subscribe_allow = ["orders.>", "_INBOX.>"]
  },
  # the system account (system_account, "SYS"): nats server report, raft peer-remove
  { name = "ops", account = "SYS" },
]
```

```shell
norca secret put nats/users/openobserve password=-
norca secret put nats/users/orders password=-
norca secret put nats/users/ops password='$2a$11$...'   # a bcrypt hash: the servers never see the password
norca rigger install <checkout>/modules/nats -name nats -f nats.vars.hcl
```

(`-namespace <ns>` with the namespace of the release; the output `notes`,
which `norca rigger module render` prints, has the commands for the
configured users.) [`examples/userpass.vars.hcl`](examples/userpass.vars.hcl)
is a complete file of values.

- **Accounts.** Every user is in an account (`account`, default
  `users_default_account` = `APP`). Accounts are isolated: subjects,
  JetStream streams and KV buckets of one account are invisible to the others
  (the module defines no exports or imports; use `auth_mode = "config"` for
  that). Every account except the system account has JetStream when
  `jetstream_enabled`. All users are in named accounts: NATS gives the global
  account no JetStream once other accounts exist.
- **Permissions** (`publish_allow`, `publish_deny`, `subscribe_allow`,
  `subscribe_deny`, `allow_responses`) restrict a user inside its account; no
  lists, no restriction. A client using JetStream needs `$JS.API.>` (or the
  API subjects it uses) to publish and `_INBOX.>` to subscribe.
- **The system account.** Users whose account is `system_account` (`SYS`)
  are in the servers' system account: the `nats` CLI's server commands. Without
  such a user the servers keep their internal system account.
- **The metrics exporter** needs no user: it reads the HTTP monitoring port,
  which NATS serves without authentication (keep it on the private network),
  and sees all accounts there.
- **TLS** works the same with this mode (`tls_enabled`, the certificates from
  the Variable). Without TLS the passwords cross the network in clear text:
  keep the client port on the VPN.
- **A supercluster** needs the same users and accounts in every region (each
  region renders its own configuration; interest crosses the gateways per
  account name), and the secrets in every region.

**Changes and reloads.** The servers wait for every secret at their start
(the template blocks until it exists, up to five minutes, then the task fails
and is restarted). A missing `password` item fails the template instead of
rendering an empty password. A **new version of a secret** is picked up by
the client agent's watch: the configuration renders again and the servers
reload (`SIGHUP`, no restart): from then on the new password applies,
connections authenticated with the old one are closed (NATS checks every
client again on a reload) and must reconnect with the new one. NATS has one
password per user, so a rotation is:

1. put the new password (or its hash) into `<users_secret_prefix>/<name>`;
   the servers reload within seconds;
2. give the client the new password (e.g. its own secret; a client that reads
   it with a `secret` block restarts with it).

Between the two steps the client can't connect. Without that gap: add a second
user in the same account, move the client to it, remove the first. Changes of
`users` (names, accounts, permissions) change the job and replace the servers
one at a time (rolling update, lame duck), like every other variable.

**Switching an existing installation** from `none`/`token`/`nkey` to
`userpass` moves the clients from the global account into named accounts: the
JetStream streams of the global account stay on disk but are not visible in
the new accounts. Recreate or migrate them before the switch.

## Multi-region walkthrough

Three regions, one per cloud (`aws`, `gcp`, `hetzner`), with the VPN between
the nodes. Every region is its own Norca cluster with its own token, so each
region's commands go to an address of that region: before the commands of a
region, set `NORCA_ADDR` to a server of that region and `NORCA_TOKEN` to a
token of that region (for example `export NORCA_ADDR=https://<server of aws>:4646`
and `export NORCA_TOKEN=<token of aws>`), and change both when you move on to
the next region. The NATS ports are bound to the VPN interface through
a client `host_network`, e.g. on every client:

```hcl
client {
  host_network "wg" {
    interface = "wg0"
  }
}
```

1. **Secrets per region** (each region has its own Variables; a shared CA
   lets the gateways verify each other). Run each command with the
   `NORCA_ADDR` and `NORCA_TOKEN` of its region:

   ```
   # NORCA_ADDR and NORCA_TOKEN of aws
   norca var put nomad/jobs/nats tls_ca=@ca.pem tls_cert=@aws.pem tls_key=@aws-key.pem client_token=<token>
   # NORCA_ADDR and NORCA_TOKEN of gcp
   norca var put nomad/jobs/nats tls_ca=@ca.pem tls_cert=@gcp.pem tls_key=@gcp-key.pem client_token=<token>
   # NORCA_ADDR and NORCA_TOKEN of hetzner
   norca var put nomad/jobs/nats ...
   ```

2. **A variable file per region**, with the gateway addresses of the other
   regions over the VPN (the static gateway port, default 7222; one URL per
   remote cluster is enough, the others are discovered):

   ```hcl
   # aws.vars.hcl
   host_network    = "wg"
   gateway_enabled = true
   tls_enabled     = true
   auth_mode       = "token"
   separate_scope  = "$${node.datacenter}"
   remote_gateways = [
     { name = "gcp",     urls = ["nats://10.20.0.11:7222", "nats://10.20.0.12:7222"] },
     { name = "hetzner", urls = ["nats://10.30.0.11:7222", "nats://10.30.0.12:7222"] },
   ]
   ```

   `gcp.vars.hcl` and `hetzner.vars.hcl` are the same with the other two
   regions in `remote_gateways`. The gateway name of a region is its
   `cluster_name`, by default the region name. The TLS certificates must be
   valid for the gateway URLs (here the VPN addresses).

3. **Deploy the module in every region**, one release per region, each sent
   to an address of its own region:

   ```
   # NORCA_ADDR and NORCA_TOKEN of aws
   norca rigger install <checkout>/modules/nats -name nats -f aws.vars.hcl
   # NORCA_ADDR and NORCA_TOKEN of gcp
   norca rigger install <checkout>/modules/nats -name nats -f gcp.vars.hcl
   # NORCA_ADDR and NORCA_TOKEN of hetzner
   norca rigger install <checkout>/modules/nats -name nats -f hetzner.vars.hcl
   ```

   (or the install request of the global registry in each region, sent to
   that region's address with the values in `ValuesJSON`). The addresses of
   the gateways of a region are listed by `norca service info nats-gateway`
   against an address of that region.

4. **Check** on any server's monitoring port (`norca service info nats-monitor`):
   `/routez` (routes to the other servers of the region), `/gatewayz`
   (outbound and inbound gateways to every other region), `/jsz` (the
   JetStream meta group spans the whole supercluster: `cluster_size` is the
   number of servers in all regions, one meta leader), `/healthz`.

### JetStream in the supercluster

- A supercluster has **one JetStream meta group** spanning all regions
  (creating and deleting streams needs a majority of all servers, e.g. 5 of
  9); the data of a stream lives only in the cluster it is placed in and
  needs only the majority of its own replicas. Losing a cloud therefore stops
  neither the streams of the other regions nor, with 3 regions of 3 servers,
  the meta group.
- Stream names are global in the supercluster: keep the region in the name,
  e.g. `ORDERS_<region>`. A stream is created in the cluster of the client
  that creates it.
- A central service can read all regions with a **mirror or sources** stream
  in its own region (`--source ORDERS_aws --source ORDERS_gcp ...`) or a
  consumer per region stream.
- Keep `jetstream_domain` empty in the supercluster. Edge sites can attach as
  leaf nodes (`leafnodes_enabled`, port 7422) with their own domain.

## The changes of the Norca region (change data capture)

With `norca_bus_leaf = true` the servers attach to the system bus of the
Norca servers as leaf nodes and receive the
[changes of the region](https://bacanoo-io.github.io/norca-doc/docs/features/change-data-capture),
one way: the bus accepts nothing from them but the fetches and
acknowledgements of their own consumers. Applications read the changes from
this NATS with its own users and accounts; only the module holds a Norca token.

1. The Norca servers run the leaf node listener:
   `server { bus { leafnodes { enabled = true } } }` (port `bus_leafnode`,
   4652; with norca-deployer `bus.leafnodes: true`).
2. An ACL policy with a `cdc` rule that allows a leaf, and a token of it:

   ```hcl
   cdc {
     receive = ["norca.eu.shop.>"]
     leaf    = true
   }
   ```

3. The secret `norca/bus/leaf` (`norca_bus_secret`) in the namespace of the
   job, with the items `token` (the secret ID of the token) and `ca` (the CA
   of the Norca servers):

   ```shell
   norca secret put norca/bus/leaf token=<secret ID> ca=@/etc/norca.d/ca.pem
   ```

4. The values:

   ```hcl
   norca_bus_leaf    = true
   norca_bus_servers = ["10.0.0.11:4652", "10.0.0.12:4652", "10.0.0.13:4652"]
   ```

The subjects of the rule arrive live in the account `norca_bus_account`
(empty: `users_default_account` with `auth_mode = "userpass"`, otherwise the
global account), e.g. `norca.eu.shop.Allocation`. After a disconnect a client
catches up from the consumer the Norca servers keep for the leaf,
`leaf-<accessor ID of the token>`, in the JetStream domain `norca-<region>`
(the NATS of the module answers the plain JetStream API itself):

```go
js, _ := jetstream.NewWithDomain(nc, "norca-eu")
cons, _ := js.Consumer(ctx, "NORCA_EVENTS_eu", "leaf-<accessor ID>")
```

A user of the account needs to subscribe to the subjects and publish to
`$JS.norca-<region>.API.CONSUMER.>` and `$JS.ACK.>`.

## Variables

See `variables.hcl` for all of them; the most important:

| Variable | Default | |
|---|---|---|
| `count` | `3` | servers in the region (odd, ≥ 3 for JetStream) |
| `driver` | `docker` | `docker`, `raw_exec`, `exec` |
| `cluster_name` | region | cluster and gateway name |
| `gateway_enabled`, `remote_gateways` | `false`, `[]` | supercluster |
| `host_network` | `""` | bind the ports to e.g. the VPN interface |
| `client_port`, `cluster_port`, `gateway_port`, `monitor_port`, `leafnode_port` | 4222, 6222, 7222, 8222, 7422 | 0 = dynamic |
| `cluster_compression`, `cluster_pool_size` | `""`, `0` | route compression (`s2_auto` over datacenters), route pooling; server defaults when unset |
| `storage` | `ephemeral_disk` | `ephemeral_disk`, `host_volume`, `path` |
| `jetstream_unique_tag`, `jetstream_server_tags` | `""`, `[]` | `"dc"`: stream replicas in different datacenters |
| `jetstream_sync_interval`, `jetstream_max_outstanding_catchup` | `""`, `""` | server defaults when empty |
| `tls_enabled`, `auth_mode` | `false`, `none` | secrets from `secrets_variable`; `auth_mode`: `none`, `token`, `nkey`, `config`, `userpass` |
| `users`, `users_secret_prefix`, `users_default_account`, `system_account` | `[]`, `nats/users`, `APP`, `SYS` | `auth_mode = "userpass"`: users, accounts, permissions; passwords from the secret store |
| `disruption_max_unavailable` | `"1"` | empty removes the block |
| `metrics_enabled`, `metrics_image`, `metrics_port` | `false`, `natsio/prometheus-nats-exporter:0.20.2`, `0` | the Prometheus exporter (0 = dynamic port) |
| `norca_bus_leaf`, `norca_bus_servers`, `norca_bus_secret`, `norca_bus_tls`, `norca_bus_account` | `false`, `[]`, `norca/bus/leaf`, `true`, `""` | the changes of the Norca region, as a leaf node of the system bus |

## Metrics

nats-server has no Prometheus endpoint, only the JSON monitoring endpoints
(`/varz`, `/connz`, `/jsz`, ...). With `metrics_enabled = true` every server
allocation also runs the official
[NATS Prometheus exporter](https://github.com/nats-io/prometheus-nats-exporter)
(Apache-2.0; image `docker.io/natsio/prometheus-nats-exporter:0.20.2`, release
of 2026-08-19, index digest
`sha256:c623b608e148e31e1c1c878673a197f1828e58ce90de4f01d22f1baa84c8fee9`)
as a poststart sidecar task `metrics`. It polls the monitoring port of its own
server (`/varz`, `/connz`, `/routez`, `/subsz`, `/healthz`, `/jsz` with
JetStream, `/gatewayz` with gateways, `/leafz` with leaf nodes) and serves
`/metrics` on the port `metrics` (dynamic unless `metrics_port`), registered
as the service `<job>-metrics` (tag `metrics`, no checks: the exporter never
holds up the deployments of the servers). The
[otel-collector module](../otel-collector/README.md) finds the instances through
the native catalog and scrapes on each node the exporters of that node.

The exporter reaches the monitoring port over plain HTTP (it has no TLS client
options); the monitoring port of this module is always plain HTTP. Metrics are
off by default so that existing installations keep their jobs unchanged.

## Development and testing

On a development agent with `raw_exec` enabled, without Docker:

```
go install github.com/nats-io/nats-server/v2@v2.15.0
norca rigger install <checkout>/modules/nats -name nats -var driver=raw_exec -var binary=$(go env GOPATH)/bin/nats-server \
  -var distinct_hosts=false -var client_port=0 -var cluster_port=0 -var monitor_port=0
```

Dynamic ports let the three servers share one node. `norca rigger module render`
prints the jobs without submitting them.

## Limitations

- The module cannot create ACL policies, Variables or secrets; it prints the
  commands.
- `auth_mode = "userpass"`: one password per user (rotation has a short gap,
  see above), no exports/imports between accounts, no per-account JetStream
  limits, leaf node authorization not configured. Checked with
  `nats-server -t` and a local single server (passwords with quotes,
  backslashes and `{{ }}`, bcrypt, account isolation, permissions, the
  reload), not on a cluster yet.
- `raw_exec` binds to the node address but has no isolation, and cannot mount
  host volumes; `SIGHUP`/`SIGUSR2` need a Unix node.
- The routes and gateways have no password authentication; protect them with
  mutual TLS and the VPN.
- Removing a server for good (scaling down, a lost node with `host_volume` or
  `path` storage) leaves an offline JetStream peer to remove manually.

## Install

From the global registry, synced once in the region:

```shell
norca rigger registry sync global
norca operator api -namespace messaging -X PUT /v1/rigger/install <<'EOF'
{"Release": "nats", "Registry": "global", "Module": "norca/nats", "Version": "~> 2.0",
 "ValuesJSON": {"jetstream_enabled": true}}
EOF
norca rigger release status nats -namespace messaging
```

In a stack the module is `source = "norca/nats"`. From a checkout of this
registry:

```shell
norca rigger install <checkout>/modules/nats -name nats -namespace messaging -f <checkout>/modules/nats/examples/userpass.vars.hcl
```

Example values are in [`examples/`](examples).

## Outputs

Outputs: `service`, `service_ref` (a `service_ref()` of the clients, `min` a majority of the servers), `client_port`, `accounts`, `jetstream_domain` and `notes`. The configuration of the server is built line by line (`locals.hcl`); the checks of the values are rules. The job ID is `job_name`, or the release's name when empty; the namespace and the region are the release's.

## History

The module was converted from the pack `nats` 0.7.0 of Norca's earlier
package manager. It is version 2.0.0 because the tag nats/v1.0.0 is the
demonstration module of the language, now `nats-demo`. Version 2.0.1 changes
no resource: this README, the comments of the examples and the descriptions
of the variables name Rigger's commands and modules instead of packs.

Version 2.1.0 adds the output `service_ref`: a `service_ref()` of the service, for the variable of the type `service_ref` of another module. The resources are the same.
