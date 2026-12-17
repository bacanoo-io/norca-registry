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

The regions stay independent: no trust root, token or secret is shared
between them, and no Norca control traffic crosses a link. Each region
trusts the public CA bundles of its peers, given as values (in git), and
only the link listeners trust them. One release of the module per region.

Needs Norca 0.3.0 or later, native mTLS on the servers of every linked
region, and Envoy on the nodes (an image or a binary; Norca does not ship
Envoy).

## How a link works

A link connects a caller region to a receiver region, for one exported
service. Here region eu calls the PostgreSQL that region us exports as `db`:

```plaintext
caller region eu                                  receiver region us
                                                    link port 8443 of the inbound nodes
client --mesh mTLS--> sidecar of us-db              (service region-link)
                        |                             |
                        v                             v
                outbound link Envoy --- mTLS ---> inbound link Envoy
                127.0.0.1:19100    SNI db.eu.us.link  chain (db, eu) -> 127.0.0.1:19001
                (group outbound)                      |
                                                      v
                                    sidecar of region-link-in --mesh mTLS--> postgres
```

The job has two groups, one per direction. Norca gives each group its own
workload identity, so the two directions have separate identities:

| Group | Exists when | Identity (SPIFFE ID) | Role |
| --- | --- | --- | --- |
| `inbound` | `exports` is not empty | `spiffe://<trust domain>/ns/<namespace>/job/<job>/group/inbound` | the link gateway: listens on the link port, the only port of the module that the peer regions reach; the callers verify this identity |
| `outbound` | `imports` is not empty | `spiffe://<trust domain>/ns/<namespace>/job/<job>/group/outbound` | the link client: the receivers admit this identity |

**Inbound (exports).** The link Envoy of the group listens on the link port
(`port`, 8443) of its nodes, with the workload certificate of the service
`region-link` (mode `app`). It requires a client certificate. Each export
has one filter chain per peer named in its `peers`, chosen by the SNI name.
A chain admits only a certificate that chains to that peer's CA bundle and
carries the SPIFFE ID of that peer's outbound group. A name with no chain is
closed. The chain hands the stream to a local port, where the sidecar of the
service `region-link-in` (mode `sidecar`, one upstream per export) takes it
into the mesh. So the receiver's intentions decide what a link reaches.

**Outbound (imports).** Each import is a local service named `local_name`
(`<peer>-<service>` by default, e.g. `us-db`) in mode `sidecar`. Its sidecar
accepts the mesh clients with mesh mTLS and enforces the caller region's
intentions for `us-db`. It forwards to the import's local port, where the
outbound link Envoy listens on 127.0.0.1. The Envoy calls the peer's link
gateways (`addresses`) over TLS. It presents the outbound group's workload
certificate, sends the SNI name of the import, and accepts only a gateway
that chains to the peer's CA bundle and carries the SPIFFE ID of the peer's
inbound group.

**Only mesh clients.** An import is reached only through an upstream of a
client's sidecar, so the caller's intentions always apply. No port of an
import without mTLS is published on the node: its local port stays in the
group's network namespace, and the port its sidecar publishes (as every
injected sidecar does, see [Ports](#ports)) takes mesh mTLS only. There is
no plain-DNS path to it.

A region may export and import at once; each link is configured on both
sides, as below.

## Install

One release per region, in each region's own cluster, with that region's
values: its exports, its imports and its peers. In a GitOps repository the
stack installs the module in every region, and the per-region values are in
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
<checkout>/modules/region-link -f <values> --region us` prints the job and
its outputs, the Envoy configurations among them, without a cluster.

Example values are in [`examples/`](examples):
[`two-regions-us.vars.hcl`](examples/two-regions-us.vars.hcl) and
[`two-regions-eu.vars.hcl`](examples/two-regions-eu.vars.hcl) are the two
sides of one link; [`envoy-binary.vars.hcl`](examples/envoy-binary.vars.hcl)
runs an Envoy installed on the nodes; [`metrics.vars.hcl`](examples/metrics.vars.hcl)
turns the metrics on. Their CA bundles are placeholders.

`peers` has no default: every export and import names a peer, and a release
without any link (`exports` and `imports` both empty) is refused.

## The values of both regions

us exports PostgreSQL to eu as `db`; eu exports its orders API to us as
`api`. Both releases are in the namespace `default` with the job
`region-link`, which the defaults of `peers.<region>.namespace` and `.job`
assume.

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

peers = {
  eu = {
    # norca mtls roots -pem, in eu
    ca_bundle = <<-EOT
      -----BEGIN CERTIFICATE-----
      ...
      -----END CERTIFICATE-----
    EOT
  }
}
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

peers = {
  us = {
    # norca mtls roots -pem, in us
    ca_bundle = <<-EOT
      -----BEGIN CERTIFICATE-----
      ...
      -----END CERTIFICATE-----
    EOT
  }
}
```

</td></tr>
</table>

What the two sides agree on, for eu's import of us's `db`:

| | in the caller's values (eu) | in the receiver's values (us) |
| --- | --- | --- |
| the export | `imports[].service = "db"` | `exports[].name = "db"` |
| the receiver | `imports[].peer = "us"`, a key of `peers` | us's own region name |
| the caller | eu's own region name | `exports[].peers` names `eu`, a key of `peers` |
| the gateways | `imports[].addresses`: us's inbound nodes, `host:port` on its link port | `port`, `host_network` and the placement of the inbound group |
| the identities | `peers.us`: `trust_domain`, `namespace`, `job`, `inbound_group` of us's release | `peers.eu`: `trust_domain`, `namespace`, `job`, `outbound_group` of eu's release |

A peer's `trust_domain` defaults to Norca's default for its region name:
lower case, characters other than `a-z 0-9 . _ -` as `-`, then `.norca`
(`eu.norca`; `us_east.norca` for `US_East`). Give it when the peer's
servers set `mtls { trust_domain = "..." }`. A peer's `namespace`, `job`,
`inbound_group` and `outbound_group` default to `default`, `region-link`,
`inbound` and `outbound`.

**SNI names.** The SNI name of a link is
`<export>.<caller region>.<receiver region>.link`, with the region names in
lower case: eu calls us's `db` as `db.eu.us.link`, us calls eu's `api` as
`api.us.eu.link`. The name selects one filter chain of the receiver, and
that chain trusts only that caller's CA bundle and SPIFFE ID: a peer that
sends another peer's name fails the chain's certificate check. The receiver
has no chain for a peer that an export's `peers` does not name.

## Intentions

The intentions of each region decide, as for any mesh connection (sidecars
deny without an intention that allows):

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

## CA bundles and rotation

A peer's `ca_bundle` is the PEM text of every root of the peer's trust
bundle, from the peer's cluster:

```shell
norca mtls roots -pem > regions/ca/us.pem     # in region us
```

`-pem` prints the active, the prepared and the retired roots. Commit the
file, and give its text as `peers.us.ca_bundle` in the values of every
region that links with us. The roots are public; no key leaves the region.

**The bundles are a Variable, not a part of the job.** The module writes
them into the Variable `nomad/jobs/<job_name>` in the namespace of the
release, one item per peer (`us`, `eu`, ...). The link tasks read it by
their workload identity, without an ACL policy, and write each bundle to
`local/peers/<peer>.pem` without a restart (`change_mode = "noop"`). The
link Envoys take each bundle through file-based SDS
(`local/envoy/peer-ca-<peer>.json`, which watches `local/peers`): a new
bundle is in force for the next TLS handshake, without a restart, and
**established links stay**. So applying a new `ca_bundle` changes the
Variable only: the job stays as it is and **no allocation is replaced**.
The CA bundle is the only value of a link that does not touch the job.
Everything else is a part of it, the Envoy configuration included, and a
change replaces allocations (see **What still interrupts links** below).

**Renewal under the same CA** needs nothing: the link Envoys read their
certificate and key through file-based SDS and take a renewed certificate
without a restart and without dropping a link.

**CA rotation without failing links.** The CA of a region rotates in two
steps, so that its peers trust the new CA before it signs anything:

1. `norca mtls ca prepare` (in us): the new CA enters us's trust bundle and
   signs nothing yet. The command prints its root ID.
2. `norca mtls roots -pem` (in us) now prints the old and the new root. Put
   them into `peers.us.ca_bundle` of every peer and apply their releases:
   their Variables change, their links stay up.
3. `norca mtls ca activate -root-id <ID>` (in us): the new CA signs, the
   clients of us issue their tasks' certificates again with it, and the old
   CA retires. The peers trust both already. Activate soon: a CA prepared
   by hand and left is activated by the leader only at two thirds of the
   active CA's lifetime, and its own lifetime started at the preparation,
   so the next rotation then comes early.
4. Later, once the retired CA has left us's trust bundle (`leaf_cert_ttl`
   plus an hour after the activation), `norca mtls roots -pem` no longer
   prints it: update the peers again to drop it.

The **automatic rotation** of the leader works the same way: at two thirds
of the CA's lifetime (`ca_cert_ttl`) it prepares the next CA, and it
activates it `ca_activation_delay` later (default `720h`, 30 days; in the
`mtls` block of the server configuration). Watch for a prepared CA
(`norca mtls roots`, or the gauge `norca.server.mtls.ca.prepared`) and
update the peers within that delay. When less than `leaf_cert_ttl` is left
of the active CA, the leader activates the prepared CA early, without
waiting for the delay, and logs a warning, so that the active CA never
expires; with no CA prepared by then, it creates and activates the next
one in one step, also with a warning. `ca_activation_delay = "0"` turns the two steps off: the
automatic rotation then activates at once.

**What still interrupts links.** No step above replaces an allocation or
closes a link. These changes do:

- `norca mtls ca rotate` prepares and activates in one step: the peers
  refuse the certificates of the new CA until their values hold it. New
  links fail until then; established links stay until they end.
- **Any change to a group.** The job holds the Envoy configuration of each
  group, so every value it is made of changes the job: adding or removing
  an export or a peer of an export (the inbound group); any change to the
  imports, a new gateway address included (the outbound group); a peer's
  `trust_domain` (which a change of the peer's trust domain needs),
  `namespace`, `job` or group (the groups that link with it); `port` and
  `host_network` (the inbound group); `local_port_base`, the metrics
  values, `envoy_image`, `envoy_log_level` and `envoy_resources` (both
  groups). Norca replaces the allocations of each changed group one at a
  time, and the links through a replaced instance are closed; their
  clients connect again. With one instance (`inbound_count` or
  `outbound_count` of 1) that direction is down while its instance is
  replaced.

So run two or more instances of each group, on different nodes, and list
every gateway of the peer in the callers' `addresses`: then the other
instances carry new links while one is replaced. Only `ca_bundle` changes
without a replacement.

## Ports

- **The ports on a node**: the link port; one port per injected sidecar
  (below); and, with `metrics_enabled`, the metrics ports. No port without
  mTLS is published, except the metrics ports.
- **The link port** (`port`, 8443): static, on `host_network` when given
  (the interface the peer regions reach). The callers' `addresses` name it.
  It is reached over **IPv4**: the groups run in Norca's bridge network,
  which has no IPv6, so the node maps the link port to the link Envoy over
  IPv4 only, and a `host_network` needs an IPv4 address.
- **The sidecar ports**: Norca publishes the inbound listener of each
  injected sidecar on a dynamic port of the node's default network, the
  port `mtls-proxy-<service>`; it takes mesh mTLS only. One in the inbound
  group (`mtls-proxy-region-link-in`), one per import in the outbound group
  (`mtls-proxy-<local_name>`). The mesh clients of the region reach them
  as they reach every sidecar, in the clients' dynamic port range (20000
  to 32000 by default); the peer regions need only the link port.
- **The local ports**, inside the groups' network namespaces only and never
  published: from `local_port_base` (19000), the inbound mesh service
  (19000), the exports (19001 and up), the outbound app service (19090),
  with `metrics_enabled` the Envoy admin interface of each group on
  127.0.0.1 (19091, the same number in both groups, each in its own
  namespace) and the imports (19100 and up). They stay **outside the clients' dynamic port
  range** (`min_dynamic_port` to `max_dynamic_port`, 20000 to 32000 by
  default), because the injected sidecars listen on a dynamic port in the
  same network namespace. The module refuses local ports in 20000-32000. On
  clients with another dynamic port range, choose `local_port_base` so that
  `local_port_base` to `local_port_base + 99 + <the number of imports>` is
  outside it.
- **With `host_network`** the link port stays outside 20000-32000 as well:
  the scheduler keeps the dynamic ports of the default network (the
  sidecars', the dynamic metrics ports) away from the static ports of that
  network only, and all of them listen in the group's one network
  namespace. The module refuses a link port in 20000-32000 with
  `host_network`.
- **The metrics ports**, with `metrics_enabled` (see [Metrics](#metrics)).

**The outbound app service in the catalog.** The service `region-link-out`
(`outbound_service`) holds the client certificate of the links (mode
`app`). It shows in the catalog with an empty address and the port 19090,
on which nothing listens and which is never published: it is there for the
identity only.

## Envoy

The link Envoys run with `envoy_driver` (`docker` by default, `podman`, or
`exec` with `envoy_binary`, an Envoy installed on the nodes), in the
network namespace of their group. Their configuration is static JSON that
the task's templates write (`local/envoy/inbound.json` or `outbound.json`,
`local/envoy/sds-cert.json`, `local/envoy/peer-ca-<peer>.json`); the peers'
CA bundles, `local/peers/<peer>.pem`, come from the Variable (see
[CA bundles and rotation](#ca-bundles-and-rotation)); the certificate and
key are the files of the mtls hook in the task's `secrets/mtls`. Before the
Variable is there, the bundle templates wait, and the task does not start.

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
among those that pass the check. The number of attempts per link: with IP
addresses only, one per address, at most three (one address: no second
attempt); when any address is a DNS name, three, because a name may
resolve to several gateways. With fewer passing gateways than attempts, an
attempt may go to a gateway already tried. When the attempts run out, the
link is closed and the client sees its connection close.

The check does not use TLS, because a TLS check would pass the
gateway and open a connection to the exported service each time. So **a
gateway with a wrong certificate or CA bundle passes the check**; it shows
only when a client connects: the link fails, and the outbound Envoy counts
the failure (`ssl.fail_verify_error`, `ssl.fail_verify_san` of the import's
cluster). Envoy logs the certificate error at `debug` only.

**Idle links.** A link that carries no byte for an hour is closed: Envoy's
TCP proxy default, which the link Envoys and every mesh sidecar on the way
keep. Keep long-lived idle connections, such as those of a connection pool,
alive below that: with the application's keepalive, or a pool's idle
timeout or maximum lifetime under an hour.

**Memory.** Each group runs its link Envoy (`envoy_resources`, 200 MHz /
128 MB by default) and one injected sidecar per mesh service (100 MHz /
128 MB each): one sidecar in the inbound group, **one sidecar per import**
in the outbound group. A region with 10 imports reserves about 1.4 GB for
its outbound group, per instance.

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
`job="region-link-out-metrics"`. The statistics are Envoy's: per export and peer
(`export_<export>_<peer>`) and per import (`import_<peer>_<service>`), the
connections, the bytes and the health of each gateway address.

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
- The local port check knows the default dynamic port range only (see
  [Ports](#ports)).
- IPv4 only: the links go over IPv4, because Norca's bridge network, where
  the link Envoys run, has no IPv6.

## Variables

| Variable | Default | |
| --- | --- | --- |
| `job_name` | `region-link` | the job, in the namespace of the release; the peers name both (`peers.<region>.job`, `.namespace`). The Variable of the CA bundles is `nomad/jobs/<job_name>` |
| `datacenters`, `node_pool`, `constraints` | `["*"]`, `""`, `[]` | placement, e.g. the pool of the gateway nodes |
| `inbound_count`, `outbound_count` | `1`, `1` | instances of each group |
| `distinct_hosts` | `true` | the instances of a group on different nodes; refused as `false` with more than one instance of a group with a static port (the link port, a static `metrics_port`) |
| `port`, `host_network` | `8443`, `""` | the link port and its host network |
| `local_port_base` | `19000` | the first local port, see [Ports](#ports) |
| `service_name` | `region-link` | the inbound link listener: the source of the receiver's intentions |
| `inbound_mesh_service` | `region-link-in` | the inbound sidecar service, with one upstream per export |
| `outbound_service` | `region-link-out` | the outbound client identity |
| `exports` | `[]` | `{name, service, namespace = "", peers}`: `name` is what the peers import (`a-z 0-9 -`); `namespace` empty: the release's |
| `imports` | `[]` | `{peer, service, local_name = "", addresses}`: `addresses` are the peer's gateways, `host:port`, the host an IPv4 address or a DNS name (its A records); an IPv6 address is refused |
| `peers` | (required) | region name -> `{ca_bundle, trust_domain = "", namespace = "default", job = "region-link", inbound_group = "inbound", outbound_group = "outbound"}` |
| `envoy_driver` | `docker` | `docker`, `podman` or `exec` |
| `envoy_image` | `""` | e.g. `docker.io/envoyproxy/envoy:v1.40.1`; empty: the node meta |
| `envoy_binary` | `""` | `exec`: the path of Envoy on the nodes |
| `envoy_log_level` | `""` | empty: the node meta (default `info`) |
| `envoy_resources` | `{cpu = 200, memory = 128}` | each link Envoy task |
| `metrics_enabled`, `metrics_port` | `false`, `0` | see [Metrics](#metrics) |

The values are checked against the `validation` blocks and rules of
[`variables.hcl`](variables.hcl) before rendering: unknown peers, duplicate
local names, names that are not SPIFFE segments or service names, region
names that differ only in case, CA bundles without a certificate, IPv6
gateway addresses, `distinct_hosts = false` with more than one instance
of a group with a static port, and ports that collide are refused with a
message.

## Outputs

- `export_chains`: one entry per export and peer: the SNI name, the peer,
  its CA file, the local port.
- `import_routes`: one entry per import: the local name and port, the SNI
  name, the gateway addresses, the peer's CA file, the connection attempts
  of a link.
- `peer_trust_domain`, `peer_spiffe_outbound`, `peer_spiffe_inbound`: per
  peer, the trust domain and the identities this region admits and
  verifies.
- `peer_ca_variable`: the path of the Variable with the CA bundles.

For review (`rigger module render`) and the module's tests only: the Envoy
configurations as the tasks write them, `inbound_envoy_config`,
`outbound_envoy_config`, `envoy_cert_secret` (the SDS file of the
certificate) and `peer_ca_secrets` (the SDS file of each peer's bundle).

## Checks

- `norca job status region-link`: the groups `inbound` (with exports) and
  `outbound` (with imports), each with the task `link` and its injected
  sidecars (`mtls-proxy-<service>`).
- `norca service info region-link`: the link listener on each inbound node
  with its link port, the addresses the peers' `addresses` name.
- `norca alloc logs <alloc> link`: the link Envoy. A peer's certificate
  error shows there at `debug` only (`envoy_log_level = "debug"`:
  `verify cert failed`); at `info` the counters `ssl.fail_verify_error` and
  `ssl.fail_verify_san` (see [Metrics](#metrics)) show it.
- `norca var get -namespace <namespace> nomad/jobs/region-link`: the peers'
  CA bundles the link tasks use, one item per peer. The Variable belongs to
  the release. Without the whole Variable the bundle templates wait and the
  task does not start. A missing item does not block: a hand edit that
  drops a peer's item renders an empty bundle file for that peer. A running
  link Envoy refuses the empty bundle and keeps its last one; a task that
  starts (a new or a restarted allocation) starts, and that peer's links
  fail until the item is back. Applying the release again restores the
  Variable.
