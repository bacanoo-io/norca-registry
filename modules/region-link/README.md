<!--
SPDX-FileCopyrightText: 2026 Norca contributors
SPDX-License-Identifier: MPL-2.0
-->

# region-link

Links services of independent Norca regions over mTLS through Envoy. A
region **exports** a local service to named peer regions; a peer **imports**
it as a local service that its mesh clients reach through their sidecars.
Any TCP protocol passes, for example the replication of a database between
two regions, or an application that writes into several regions.

The regions stay independent: no token or secret moves between them, and
no Norca control traffic crosses a link. The link gateways present **link
certificates** of the **region link CA**: one link root that every linked
region trusts, and in each region a link intermediate that may sign the
link identities of that region only. The deployer sets it up and renews it;
nobody makes or copies a certificate by hand. One release of the module per
region.

The link table (which exports, peers and imports there are) is in
Variables, which the running link Envoys apply: adding or removing a peer,
an export or an import, or changing an import's gateway addresses replaces
no allocation and closes no connection of the other links.

Needs Norca 0.3.0 or later with native mTLS on the servers of every linked
region, the region link CA installed in every linked region (see [The link
CA](#the-link-ca)), clients that advertise the node attribute
`norca.mtls.link`, and Envoy on the nodes (an image or a binary; Norca does
not ship Envoy).

## How a link works

A link connects a caller region to a receiver region, for one exported
service. Here region eu calls the PostgreSQL that region us exports as `db`:

```plaintext
caller region eu                                      receiver region us
                                                        link port 8443 of the inbound nodes
client --mesh mTLS--> outbound link Envoy               (service region-link)
(its sidecar's        port imports, chain us-db           |
 upstream us-db)      intentions -> import_us_db          v
                        |                             inbound link Envoy
                        +------- link mTLS ---------> chain (db, eu) -> 127.0.0.1:19001
                        SNI db.eu.us.link                 |
                        (group outbound)                  v
                                    sidecar of region-link-in --mesh mTLS--> postgres
```

The job has two groups, one per direction. Norca gives each group its own
workload identity and its own link identity:

| Group | Exists when | Link identity (SPIFFE ID) | Role |
| --- | --- | --- | --- |
| `inbound` | `exports` is not empty | `spiffe://<region>.link/ns/<namespace>/job/<job>/group/inbound` | the link gateway: listens on the link port, the only port of the module that the peer regions reach; the callers verify this identity |
| `outbound` | `imports` is not empty | `spiffe://<region>.link/ns/<namespace>/job/<job>/group/outbound` | the link client: the receivers admit this identity |

`<region>` is the region name in lower case: the **link trust domain** of
region `US-East` is `us-east.link`.

**Inbound (exports).** The link Envoy of the group listens on the link port
(`port`, 8443) of its nodes, with the link certificate of the service
`region-link` (mode `app`, `link = true`). It requires a client
certificate. Each export has one filter chain per peer named in its
`peers`, chosen by the SNI name. A chain admits only a link certificate
that chains to the link root and carries the link SPIFFE ID of that peer's
outbound group. A name with no chain is closed. The chain hands the stream
to a local port, where the sidecar of the service `region-link-in` (mode
`sidecar`, one upstream per export) takes it into the mesh. So the
receiver's intentions decide what a link reaches.

**Outbound (imports).** Each import is a local service named `local_name`
(`<peer>-<service>` by default, e.g. `us-db`) in mode `app` with
`envoy_rbac = true`, on the outbound group's port `imports`. The mesh
clients' sidecars connect to it as to any service: with the SNI name
`us-db.service.<namespace>.<region>.norca` and their workload certificates.
The outbound link Envoy listens on that port with one filter chain per
import, chosen by that name. A chain serves the outbound group's workload
certificate (its DNS names are the group's services, the imports among
them), requires a client certificate of the region's workload CA, and
applies the region's intentions for `us-db`: Norca's client writes them as
an Envoy RBAC file that the Envoy loads. Then it calls the peer's link
gateways (`addresses`) with the link certificate of the outbound group and
the SNI name of the import, and accepts only a gateway that chains to the
link root and carries the link SPIFFE ID of the peer's inbound group.

**Only mesh clients.** An import is reached only with mesh mTLS: the port
`imports` requires a certificate of the region's workload CA and allows
only the callers the intentions allow. A name no import has finds no chain
and is closed. There is no plain-DNS and no plain-TCP path to an import.

A region may export and import at once; each link is configured on both
sides, as below.

## The link CA

One **link root** for all linked regions, kept outside the clusters, and
one **link intermediate** per region, kept by the region's servers (its key
never leaves the region). The intermediate carries a name constraint: it
signs only link identities under the region's link trust domain, so a
region cannot speak for another. Every task of a group with a
`mtls { link = true }` service gets a link certificate (`link-cert.pem`,
`link-key.pem` and the root as `link-bundle.pem` in its `secrets/mtls`),
renewed like its workload certificate. The link CA does not touch the
mesh: no workload trusts it, and a rotation of a region's workload CA does
not touch the links.

**With the deployer** (recommended), the same block in the plan of every
region:

```yaml
security:
  region_links:
    ca: AUTO_GENERATE
    ca_dir: ../link-ca   # the same directory for the plans of every region
```

The first `apply` creates the root in `ca_dir` (its key encrypted with the
deployer's master key when one is set; without one the key is written in
the clear and `apply` warns); every `apply`, `gitops run` and pass of
`gitops daemon` gives the region its intermediate and renews it before it
expires. Apply one region first and commit `ca_dir` before you apply the
next. The deployer's documentation (multi-region, security) describes the
step, where the root key lives and how to keep it safe.

**Without the deployer**, with the CLI:

```shell
norca mtls link-ca create-root -out ./link-ca                 # once, on a machine outside the clusters
norca mtls link-ca request > us.csr                           # in region us
norca mtls link-ca sign -root-cert ./link-ca/link-root.pem \
  -root-key ./link-ca/link-root.key -region us us.csr > us-intermediate.pem
norca mtls link-ca install us-intermediate.pem ./link-ca/link-root.pem   # in region us
norca mtls link-ca status                                     # in region us
```

Repeat `request`, `sign` and `install` in every linked region, and again
before an intermediate ends (2 years; `status` shows the end, and the
servers warn when less than a third is left). A new intermediate chains to
the same root, so the peers notice nothing.

**Region names.** A region with links needs a name that is one DNS label
of letters, digits and `-` (not first or last, at most 63 characters):
the link trust domain is `<lower-case region>.link`, and the SNI names hold
the region names. The module refuses other names, its own region's and its
peers'.

**Clients.** The job runs only on clients that advertise the node attribute
`norca.mtls.link` (a constraint of the job): the clients that write link
certificates and the RBAC file of the intentions, and update sidecar
upstreams in place. On a region whose clients are all older, the job finds
no node and is not placed.

## Install

One release per region, in each region's own cluster, with that region's
values: its exports and its imports. In a GitOps repository the stack
installs the module in every region, and the per-region values are in
`regions/<region>.vars.hcl`.

```shell
# in region us (a server of us as NORCA_ADDR)
norca rigger registry sync global
norca rigger install norca/region-link --name region-link -f regions/us.vars.hcl
# in region eu (a server of eu as NORCA_ADDR)
norca rigger registry sync global
norca rigger install norca/region-link --name region-link -f regions/eu.vars.hcl
```

In a stack the module is `source = "norca/region-link"`. From a checkout of
this registry: `norca rigger install <checkout>/modules/region-link --name
region-link -f <values>`. `norca rigger module render
<checkout>/modules/region-link -f <values> --region us` prints the job, the
Variables of the link table and the outputs, the Envoy configurations among
them, without a cluster.

Example values are in [`examples/`](examples):
[`two-regions-us.vars.hcl`](examples/two-regions-us.vars.hcl) and
[`two-regions-eu.vars.hcl`](examples/two-regions-eu.vars.hcl) are the two
sides of one link; [`envoy-binary.vars.hcl`](examples/envoy-binary.vars.hcl)
runs an Envoy installed on the nodes; [`metrics.vars.hcl`](examples/metrics.vars.hcl)
turns the metrics on.

`exports` has no default: a region that only imports writes `exports = []`.
A release without any link (`exports` and `imports` both empty) is refused.

## The values of both regions

us exports PostgreSQL to eu as `db`; eu exports its orders API to us as
`api`. Both releases are in the namespace `default` with the job
`region-link`: the defaults, so neither side needs `peers`.

<table>
<tr><th>region us (<code>regions/us.vars.hcl</code>)</th><th>region eu (<code>regions/eu.vars.hcl</code>)</th></tr>
<tr><td>

```hcl
exports = [
  { name = "db", service = "postgres",
    peers = ["eu"] },
]

imports = [
  { peer = "eu", service = "api",
    addresses = ["gw1.eu.example.net:8443",
                 "gw2.eu.example.net:8443"] },
]
```

</td><td>

```hcl
exports = [
  { name = "api", service = "orders-api",
    peers = ["us"] },
]

imports = [
  { peer = "us", service = "db",
    addresses = ["gw1.us.example.net:8443"] },
]
```

</td></tr>
</table>

No CA, no certificate and no key in the values: the links trust the region
link CA.

What the two sides agree on, for eu's import of us's `db`:

| | in the caller's values (eu) | in the receiver's values (us) |
| --- | --- | --- |
| the export | `imports[].service = "db"` | `exports[].name = "db"` |
| the receiver | `imports[].peer = "us"` | us's own region name |
| the caller | eu's own region name | `exports[].peers` names `eu` |
| the gateways | `imports[].addresses`: us's inbound nodes, `host:port` on its link port | `port`, `host_network` and the placement of the inbound group |
| the identities | us's release: the defaults, or `peers.us` | eu's release: the defaults, or `peers.eu` |

**`peers`, only when an identity differs.** The peer regions follow from
`exports` and `imports`. A peer's link identity is its region, the
namespace and job of its release, and its groups; they default to
`default`, `region-link`, `inbound` and `outbound`. Give `peers` only for a
peer whose release differs:

```hcl
peers = {
  us = { namespace = "links", job = "rl" }
}
```

A key of `peers` that no export or import names is refused (a misspelt
region would do nothing). The `ca_bundle` and `trust_domain` of 0.1.0 are
refused with a message: remove them.

**Who owns a link identity.** Whoever may submit the job `<job>` in the
namespace `<namespace>` of a region owns that region's link identities
`.../ns/<namespace>/job/<job>/group/<group>`: the servers of the region
sign the link certificate for any allocation of that job and group. That
holds in a region listed as a peer that runs no such group too: an
export-only region has no `outbound` group, yet the regions that export to
it admit its `outbound` identity. So install the release in a namespace
where only its operators have `submit-job`, and do not list a peer for an
export before that peer's release exists.

**SNI names.** The SNI name of a link is
`<export>.<caller region>.<receiver region>.link`, with the region names in
lower case: eu calls us's `db` as `db.eu.us.link`, us calls eu's `api` as
`api.us.eu.link`. The name selects one filter chain of the receiver, and
that chain admits only that caller's link SPIFFE ID: a peer that sends
another peer's name fails the chain's certificate check. The receiver has
no chain for a peer that an export's `peers` does not name.

## Intentions

The intentions of each region decide, as for any mesh connection (no
connection without an intention that allows it):

- **In the receiver**, a link reaches an exported service as the service
  `region-link` (`service_name`) of the namespace of the release. For us's
  export of `postgres` in the namespace `data`, with the release in
  `default`:

  ```shell
  norca service intention create -namespace data default/region-link postgres
  ```

- **In the caller**, a local client reaches an import as its `local_name`,
  a service of the namespace of the release. For eu's client `billing` in
  the namespace `apps` and the import `us-db`:

  ```shell
  norca service intention create -namespace default apps/billing us-db
  ```

  The client's sidecar has an upstream of it:

  ```hcl
  mtls {
    mode = "sidecar"
    upstream "us-db" {
      service    = "us-db"
      namespace  = "default"
      local_port = 5432
    }
  }
  ```

The receiver admits a peer region's link, not single remote workloads;
which callers of the peer use the link is decided by the peer's own
intentions.

**An intention change for an import applies to new connections only.**
The outbound link Envoy reads the intentions for the imports from the RBAC
file that the client writes again when they change, and Envoy applies a
new version to new connections. A caller whose intention was removed or
denied is refused at its next connection, but its **established
connections through an import stay open** until they close by themselves.
To cut them at once, restart the caller's allocation. Other callers and
other imports are not touched.

## Changing the links

A link change is a new install of the release with new values. Rigger
writes the Variables of the link table (`nomad/jobs/<job_name>/inbound` and
`/outbound`) before the job; the link tasks render them into Envoy's
listener and cluster files without a restart, and Envoy updates its
listeners and clusters in place. It drains only the filter chains a change
adds, changes or removes; the connections of the other links stay.

| Change | What it touches | Connections closed |
| --- | --- | --- |
| a peer added to an export | the inbound Variable | none |
| a peer removed from an export | the inbound Variable | that peer's links to that export |
| a peer's identity changed (`peers`) | the Variables | that peer's links |
| an import's gateway addresses changed | the outbound Variable | none: established connections stay on the old address until either end closes them, new connections go to the new addresses; when an old gateway goes away, its connections break with it |
| an export added or removed | the inbound Variable, and the upstreams of `region-link-in`'s sidecar, which its running Envoy takes in place | the removed export's links |
| an import added or removed | the outbound Variable, and an `app`-mode service of the outbound group (an in-place update of the job; Norca issues the group's certificate again at once with the new name) | the removed import's connections |

The first export or the first import adds a group to the job, and the last
one removes it: that starts or stops the group's allocations, and does not
touch the other group.

**Stable export ports.** Each export has a local port in the inbound group
(`local_port`, by default `local_port_base + 1 + its index`): the sidecar
of `region-link-in` listens on it. A port that moves replaces that export's
sidecar listener and closes its links. So:

- add exports at the end of the list;
- before removing an export that is not the last, pin `local_port` on the
  exports after it, to the ports they have;
- an export added after pinned ones may get a default port that a pinned
  export has: the install is refused, give the new or moved export a free
  `local_port`.

**When an install does not finish.** Rigger writes the Variables before the
job. When the job is then held at an approval gate, or rejected:

- an added export or import takes no traffic until its job version runs:
  the Envoys have its chain and cluster, but the sidecar upstream of a new
  export, or the service, certificate name and intentions of a new import,
  come with the job;
- a removed export, peer or import is down at once, whatever happens to the
  job;
- a rejected job does not roll the Variables back: a removed link stays
  down until the next install. Fix the cause and install again, or install
  the previous values again to restore the link.

Other links are never affected.

**What still replaces allocations.** These replace the allocations of a
group, one at a time; the links through a replaced instance are closed and
their clients connect again:

- `port`, `host_network`, `local_port_base`, `metrics_enabled`,
  `metrics_port`;
- `envoy_driver`, `envoy_image`, `envoy_binary`, `envoy_log_level`,
  `envoy_resources`;
- an upgrade of the module that changes the job;
- node drains and node failures.

The other values outside the link table (the placement values, the service
names, `job_name`) change the job too, and Norca updates it as it updates
any job.

With one instance (`inbound_count` or `outbound_count` of 1) that direction
is down while its instance is replaced. So run two or more instances of
each group, on different nodes, and list every gateway of the peer in the
callers' `addresses`: then the other instances carry new links while one is
replaced.

**Size.** A Variable holds at most 64 KiB, and each direction's link table
is one Variable: about **50 export × peer chains** inbound, or about
**18 to 20 imports** outbound (an import, its chain and its cluster, takes
about 3.2 KB with two gateway addresses; long names and many addresses take
more). The module refuses a larger link table.

**Splitting the links means a pair of releases.** A region admits and
verifies **one** link identity per peer region (`peers` has one entry per
region), so a second release on one side needs a matching second release
on the other side, and each release links only with its partner. To move
some of eu's imports from us into a second release:

- us installs a second release (say `job_name = "rl2"`) with its own
  `port` and its own service names (`service_name`,
  `inbound_mesh_service`, `outbound_service`), exporting the services eu
  moves, with `peers = { eu = { job = "rl2" } }`;
- eu installs a second release `rl2` with its own service names, importing
  those services with `addresses` on us's second release's gateways and
  `port`, with `peers = { us = { job = "rl2" } }`;
- both first releases drop the moved links and keep their `peers` as they
  are.

Do not point the first release's `peers` at the second release: it would
admit and verify only the second release's identity and cut every link of
the first. Two releases in different namespaces work the same way, with
`namespace` instead of `job` in `peers`.

## Upgrading from 0.1.0

0.1.0 and 0.2.0 regions do not link with each other: 0.1.0 trusts the
peers' workload CAs, 0.2.0 the region link CA. Upgrade all linked regions
together:

1. Install the link CA in every linked region (the deployer's
   `security.region_links` and `apply`, or the CLI above).
2. Remove `ca_bundle` and `trust_domain` from the values, and `peers`
   altogether where the identities are the defaults. A region that only
   imports adds `exports = []`.
3. Upgrade the module in every linked region. The upgrade changes the job
   and replaces the allocations once; the links are down until both sides
   of a link run 0.2.0.

## Ports

- **The ports on a node**: the link port (inbound group); the port
  `imports` (outbound group); the port of the inbound group's injected
  sidecar; and, with `metrics_enabled`, the metrics ports. No port without
  mTLS is published, except the metrics ports.
- **The link port** (`port`, 8443): static, on `host_network` when given
  (the interface the peer regions reach). The callers' `addresses` name it.
  It is reached over **IPv4**: the groups run in Norca's bridge network,
  which has no IPv6, so the node maps the link port to the link Envoy over
  IPv4 only, and a `host_network` needs an IPv4 address.
- **The port `imports`**: dynamic, on the node's default network; the
  mesh clients of the region reach every import there (the catalog has
  each import's service on it). It takes mesh mTLS only, and maps to
  `local_port_base + 100` (19100) in the group's network namespace.
- **The sidecar port**: Norca publishes the inbound listener of the
  injected sidecar of `region-link-in` on a dynamic port of the node's
  default network (`mtls-proxy-region-link-in`); it takes mesh mTLS only.
  The peer regions need only the link port.
- **The local ports**, inside the groups' network namespaces only: from
  `local_port_base` (19000), the inbound mesh service (19000), the exports
  (19001 to 19089), the outbound app service (19090), with
  `metrics_enabled` the Envoy admin interface of each group on 127.0.0.1
  (19091, the same number in both groups, each in its own namespace), and
  the listener of the imports (19100). They stay **outside the clients'
  dynamic port range** (`min_dynamic_port` to `max_dynamic_port`, 20000 to
  32000 by default), because the injected sidecar and a dynamic metrics
  port listen on their own numbers in the same network namespace. The module
  refuses local ports in 20000-32000. On clients with another dynamic port
  range, choose `local_port_base` so that `local_port_base` to
  `local_port_base + 100` is outside it.
- **With `host_network`** the link port stays outside 20000-32000 as well:
  the scheduler keeps the dynamic ports of the default network (the
  sidecar's, the dynamic metrics ports) away from the
  static ports of that network only, and all of them listen in the group's
  one network namespace. The module refuses a link port in 20000-32000 with
  `host_network`.
- **The metrics ports**, with `metrics_enabled` (see [Metrics](#metrics)).

**The outbound app service in the catalog.** The service `region-link-out`
(`outbound_service`) holds the link certificate of the outbound group (mode
`app`, `link = true`). It shows in the catalog with an empty address and
the port 19090, on which nothing listens and which is never published: it
is there for the identity only.

## Envoy

The link Envoys run with `envoy_driver` (`docker` by default, `podman`, or
`exec` with `envoy_binary`, an Envoy installed on the nodes), in the
network namespace of their group. Their task's templates write:

- the bootstrap (`local/envoy/inbound.json` or `outbound.json`) and the SDS
  files of the certificates (`local/envoy/sds-link-cert.json`,
  `sds-link-bundle.json`, and in the outbound group `sds-cert.json` and
  `sds-bundle.json` of the workload certificate and bundle), fixed by the
  module's settings; the certificates and keys themselves are the files of
  Norca's mtls hook in the task's `secrets/mtls`, which Envoy reads again
  when they are renewed;
- the listeners and clusters of the link table (`local/envoy/xds/lds.json`
  and `cds.json`) from the Variable of the group, without a restart
  (`change_mode = "noop"`): Envoy watches the directory and applies a new
  file in place. Before the Variable is there, these templates wait and the
  task does not start.

In the outbound group, the RBAC file of the intentions is Norca's
(`secrets/mtls/rbac.json`, written before the task starts and again when
the intentions or the group's services change). Until the client has read
the intentions, it denies every connection.

The **image** and the **log level** default to the node meta of the
injected sidecars, `norca.mtls.envoy_image` and `norca.mtls.envoy_log_level`
(the image also from `norca.mtls.envoy_registry`, `envoy_tag` and
`envoy_digest`). The client fills in Norca's defaults when a node does not
set them (`docker.io/envoyproxy/envoy:v1.40.1`, `info`). `envoy_image` and
`envoy_log_level` set them for the release.

**Health checks.** The outbound Envoy checks each gateway address of an
import with a plain TCP connection every 10 seconds (2 failures take it
out, 1 success brings it back). A link goes only to a gateway that passes:
there is no panic mode, so when every gateway fails, a new link fails at
once instead of trying failing gateways. Every address a DNS name of
`addresses` resolves to is a gateway of its own, with its own check.

**Attempts.** A link whose gateway refuses the connection or the TLS
handshake is attempted again, on the next gateway in round-robin order
among those that pass the check. A link has three attempts, whatever the
addresses: the number is part of the import's filter chain, so it must not
change with the addresses (a changed chain would be drained, cutting the
import's established links). With fewer passing gateways than attempts, an
attempt goes to a gateway already tried; with one address, every attempt
goes to it. When the attempts run out, the link is closed and the client
sees its connection close.

The check does not use TLS, because a TLS check would pass the gateway and
open a connection to the exported service each time. So **a gateway with a
wrong certificate passes the check** (no link certificate yet, another
link root, another identity); it shows only when a client connects: the
link fails, and the outbound Envoy counts the failure
(`ssl.fail_verify_error`, `ssl.fail_verify_san` of the import's cluster).
Envoy logs the certificate error at `debug` only.

**Idle links.** A link that carries no byte for an hour is closed: Envoy's
TCP proxy default, which the link Envoys and every mesh sidecar on the way
keep. Keep long-lived idle connections, such as those of a connection pool,
alive below that: with the application's keepalive, or a pool's idle
timeout or maximum lifetime under an hour.

**Memory.** Each group runs its link Envoy (`envoy_resources`, 200 MHz /
128 MB by default); the inbound group also runs the injected sidecar of
`region-link-in` (100 MHz / 128 MB). The outbound group has no injected
sidecar, however many imports it has.

## Metrics

With `metrics_enabled = true` each link Envoy has:

- its admin interface on `127.0.0.1` and the local port
  `local_port_base + 91` (19091) only, inside the group's network
  namespace: not a port of the group, so not published on the node;
- a listener on the port `metrics` (dynamic, or `metrics_port` for the
  inbound group and `metrics_port + 1` for the outbound group, on the
  default network of the node) whose only route forwards
  `GET /stats/prometheus` to the admin interface; every other request,
  `POST /quitquitquit` and `/logging` included, finds no route (404);
- a service tagged `metrics`, without mTLS: `<service_name>-metrics` for
  the inbound group (`region-link-metrics`), `<outbound_service>-metrics`
  for the outbound group (`region-link-out-metrics`).

The [otel-collector module](../otel-collector/README.md) scrapes them with
`region_link_metrics_services = ["region-link-metrics",
"region-link-out-metrics"]` and the namespace of the release in its
`discovery_namespaces`. The otel-collector names the scrape job of each
service after it, so the metrics carry `job="region-link-metrics"` and
`job="region-link-out-metrics"`. The statistics are Envoy's: per export and
peer (`export_<export>_<peer>`) and per import (`import_<peer>_<service>`),
the connections, the bytes and the health of each gateway address; and the
intentions of the imports (`norca_intentions.rbac.allowed` and `.denied`).

A static `metrics_port` stays out of the clients' dynamic port range, the
local ports and the link port; the module refuses it otherwise.

## Limitations

- **No failover between regions.** An import reaches the gateways of one
  peer region. When that region is down, the import is down; no other
  region takes over its traffic.
- No discovery across regions: the peers' gateway addresses and exported
  names are values.
- One release per region; the module never installs into several regions
  in one request.
- The size of a link table (see [Changing the links](#changing-the-links)).
- The local port check knows the default dynamic port range only (see
  [Ports](#ports)).
- IPv4 only: the links go over IPv4, because Norca's bridge network, where
  the link Envoys run, has no IPv6.

## Variables

| Variable | Default | |
| --- | --- | --- |
| `job_name` | `region-link` | the job, in the namespace of the release; the peers name both when they are not the defaults (`peers.<region>.job`, `.namespace`). The Variables of the link table are `nomad/jobs/<job_name>/inbound` and `/outbound` |
| `datacenters`, `node_pool`, `constraints` | `["*"]`, `""`, `[]` | placement, e.g. the pool of the gateway nodes |
| `inbound_count`, `outbound_count` | `1`, `1` | instances of each group |
| `distinct_hosts` | `true` | the instances of a group on different nodes; refused as `false` with more than one instance of a group with a static port (the link port, a static `metrics_port`) |
| `port`, `host_network` | `8443`, `""` | the link port and its host network |
| `local_port_base` | `19000` | the first local port, see [Ports](#ports) |
| `service_name` | `region-link` | the inbound link listener: the source of the receiver's intentions |
| `inbound_mesh_service` | `region-link-in` | the inbound sidecar service, with one upstream per export |
| `outbound_service` | `region-link-out` | the outbound link identity |
| `exports` | (required, `[]` for none) | `{name, service, namespace = "", peers, local_port = null}`: `name` is what the peers import (`a-z 0-9 -`); `namespace` empty: the release's; `local_port` see [Stable export ports](#changing-the-links) |
| `imports` | `[]` | `{peer, service, local_name = "", addresses}`: `addresses` are the peer's gateways, `host:port`, the host an IPv4 address or a DNS name (its A records); an IPv6 address is refused |
| `peers` | `{}` | region name -> `{namespace = "default", job = "region-link", inbound_group = "inbound", outbound_group = "outbound"}`, only for a peer whose release differs |
| `envoy_driver` | `docker` | `docker`, `podman` or `exec` |
| `envoy_image` | `""` | e.g. `docker.io/envoyproxy/envoy:v1.40.1`; empty: the node meta |
| `envoy_binary` | `""` | `exec`: the path of Envoy on the nodes |
| `envoy_log_level` | `""` | empty: the node meta (default `info`) |
| `envoy_resources` | `{cpu = 200, memory = 128}` | each link Envoy task |
| `metrics_enabled`, `metrics_port` | `false`, `0` | see [Metrics](#metrics) |

The values are checked against the `validation` blocks and rules of
[`variables.hcl`](variables.hcl) before rendering: region names that are
not one DNS label or differ only in case, keys of `peers` no link names,
`ca_bundle` and `trust_domain`, duplicate local names or local ports,
names that are not SPIFFE segments or service names, IPv6 gateway
addresses, `distinct_hosts = false` with more than one instance of a group
with a static port, ports that collide, and a link table past 64 KiB are
refused with a message.

## Outputs

- `export_chains`: one entry per export and peer: the SNI name, the peer,
  the link SPIFFE ID it admits, the local port.
- `import_routes`: one entry per import: the local name, its mTLS name (the
  SNI name of the consumers), the link SNI name, the gateway addresses, the
  link SPIFFE ID it verifies, the connection attempts of a link.
- `link_trust_domain`, `peer_spiffe_outbound`, `peer_spiffe_inbound`: the
  link trust domains, and per peer the link identities this region admits
  and verifies.
- `link_variables`: the paths of the Variables of the link table.

For review (`rigger module render`) and the module's tests only: the Envoy
configurations as the tasks write them, `inbound_envoy_config`,
`outbound_envoy_config`, `link_tables` (the listeners and clusters of each
Variable), `envoy_link_cert_secret`, `envoy_link_bundle_secret`,
`envoy_cert_secret` and `envoy_bundle_secret` (the SDS files).

## Checks

- `norca job status region-link`: the groups `inbound` (with exports) and
  `outbound` (with imports), each with the task `link`; the inbound group
  also with the injected sidecar `mtls-proxy-region-link-in`.
- `norca service info region-link`: the link listener on each inbound node
  with its link port, the addresses the peers' `addresses` name.
- `norca mtls link-ca status`: the region's link intermediate, its end and
  the fingerprint of the link root; the same root in every linked region.
- `norca var get -namespace <namespace> nomad/jobs/region-link/inbound`
  (and `/outbound`): the link table the link tasks use, the items
  `listeners` and `clusters`. The Variables belong to the release; applying
  the release again restores them.
- `norca alloc logs <alloc> link`: the link Envoy. A peer's certificate
  error shows there at `debug` only (`envoy_log_level = "debug"`:
  `verify cert failed`); at `info` the counters `ssl.fail_verify_error` and
  `ssl.fail_verify_san` (see [Metrics](#metrics)) show it.
