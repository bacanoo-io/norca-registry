<!--
SPDX-FileCopyrightText: 2026 Norca contributors
SPDX-License-Identifier: MPL-2.0
-->

# otel-collector

The [OpenTelemetry Collector](https://opentelemetry.io/docs/collector/) on
every node of a Norca cluster (a system job), shipping to
[OpenObserve](../openobserve/README.md):

- **metrics of the node and the platform**, on by default: the host, the
  Norca agent, and the NATS, Forgejo, Consul and PostgreSQL
  instances of the node, found through the native catalog, and the link
  Envoys of the region-link module when named;
- the **Norca agent** either scraped (its Prometheus output, the default) or,
  in the **OTLP mode** (`nomad_otlp_enabled`), pushing OTLP to the collector
  on `127.0.0.1:4317`;
- an **OTLP receiver on every node** (gRPC 4317, HTTP 4318) for the traces,
  metrics and logs of the applications (APM);
- export over **OTLP/HTTP** with the ingest credentials the openobserve module
  writes into the built-in secret store, over TLS that trusts **Norca's CA**
  (the collector's own workload identity) by default.

## License and image

The collector is **Apache-2.0** software of the OpenTelemetry project. Norca
does not ship it: the module references the official image of the contrib
distribution, and the nodes pull it.

| | |
| --- | --- |
| Default image | `docker.io/otel/opentelemetry-collector-contrib:0.162.0` (release [v0.162.0](https://github.com/open-telemetry/opentelemetry-collector-releases/releases/tag/v0.162.0), 2026-09-29) |
| Index digest | `sha256:39923a8e431bd1f57be82411999d389fcfe40857492e4365456d97a4c1f74be6` (linux/amd64, arm64 and more) |
| Image | `FROM scratch`, `/otelcol-contrib`, user `10001:10001`, no shell |

The contrib distribution contains every component the module uses (checked in
its `manifest.yaml` at v0.162.0): the receivers `otlp`, `host_metrics`,
`prometheus` (with all Prometheus service discoveries, `nomad_sd_configs`
among them) and `postgresql`; the processors `memory_limiter`, `resource`,
`batch`; the exporter `otlp_http`; the extensions `health_check` and
`basicauth`. The module uses the component names of this release
(`host_metrics`, `otlp_http`; the old names are deprecated aliases). Pin the
digest with `image_digest`; mirror the image for air-gapped clusters.

## Prerequisites

1. **The openobserve module, in the same namespace**: the collector reads the
   secret `ingest_secret_path` (`openobserve/ingest`) its bootstrap task
   writes, and finds OpenObserve as the catalog service `openobserve_service`
   of its namespace. The task waits up to 15 minutes for the secret.
2. **The agents' telemetry**, in one of two modes, in the configuration of
   every agent on the nodes of the collector:

   - **Scrape mode** (default, `nomad_otlp_enabled = false`): the agent's
     Prometheus output, which the collector scrapes:

     ```hcl
     telemetry {
       publish_allocation_metrics = true
       publish_node_metrics       = true

       prometheus {
         enabled = true
       }
     }
     ```

   - **OTLP mode** (`nomad_otlp_enabled = true`): the agent pushes OTLP/gRPC
     to the collector of its node, in plain text on the loopback interface
     (the defaults of the `otlp` block); the agent needs no Prometheus output:

     ```hcl
     telemetry {
       publish_allocation_metrics = true
       publish_node_metrics       = true

       otlp {
         endpoint = "127.0.0.1:4317"   # the default; nomad_otlp_port of the module
       }
     }
     ```

   See [Agents in the OTLP mode](#agents-in-the-otlp-mode) for servers that
   run no client.

3. **The host's root directory as a host volume** on every client, read-only,
   for the host metrics (the Docker driver does not mount host paths unless
   its `volumes` are enabled; a host volume needs no driver change):

   ```hcl
   client {
     host_volume "hostfs" {
       path      = "/"
       read_only = true
     }
   }
   ```

   Without it set `host_root_volume = ""`: cpu, memory and load are still the
   host's (the kernel's view), the filesystems and disks those of the
   container.
4. **The agent's HTTPS**: with `tls { http = true }` set `nomad_address =
   "https://127.0.0.1:4646"` and put the CA of the agent certificates into the
   secret store (`nomad_ca_secret_path`, item `ca`): `norca tls cert create`
   certificates carry `127.0.0.1` and `localhost`.
5. Docker on the nodes; the collector runs with host networking.

## Install

From the global registry, synced once in the region:

```shell
norca rigger registry sync global
norca secret put -namespace observability norca/agent-ca ca=@/etc/norca.d/tls/norca-agent-ca.pem
norca operator api -namespace observability -X PUT /v1/rigger/install <<'EOF'
{"Release": "otel-collector", "Registry": "global", "Module": "norca/otel-collector", "Version": "~> 0.2",
 "ValuesJSON": {"nomad_address": "https://127.0.0.1:4646", "nomad_ca_secret_path": "norca/agent-ca"}}
EOF
norca job status -namespace observability otel-collector
```

In a stack the module is `source = "norca/otel-collector"` with
`namespace = "observability"`. From a checkout of this registry:

```shell
norca rigger install <checkout>/modules/otel-collector -name otel-collector -namespace observability \
  -f <checkout>/modules/otel-collector/examples/observability.vars.hcl
```

Example values are in [`examples/`](examples).

## What it collects

Every collector scrapes only what runs on **its own node**: the services of
the catalog are filtered by the node ID of the instance
(`__meta_nomad_node_id`, compared with `${node.unique.id}` of the task).

| Source | Variable (default) | How | Needs |
| --- | --- | --- | --- |
| Host | `hostmetrics_enabled` (on) | `host_metrics` receiver, `root_path: /hostfs`: cpu, memory, load, disk, filesystem, network, paging (no per-process metrics, they need root) | the `hostfs` host volume |
| Norca agent | `nomad_metrics_enabled` (on) | Prometheus scrape of `<nomad_address>/v1/metrics?format=prometheus`: servers, clients, allocations, the jobs of the node | `telemetry { prometheus { enabled = true } }`; **no ACL token** (the endpoint has no ACL check in Nomad 1.6.5/Norca) |
| Norca agent, OTLP mode | `nomad_otlp_enabled` (off) | the agent pushes OTLP/gRPC to the receiver `otlp/agent` on `127.0.0.1:<nomad_otlp_port>` (4317); the scrape above is off | the agent's `otlp` block |
| NATS | `nats_metrics_enabled` (on) | service `nats-metrics` (the exporter of the nats module, `metrics_enabled = true` there): `/metrics` | nats-server has no Prometheus endpoint, hence the exporter |
| RustFS | (rustfs module: `metrics_enabled`) | RustFS 1.0.1 has no Prometheus endpoint; it **pushes** OTLP/HTTP to the OTLP receiver of the collector of its node | `otlp_enabled` (on) |
| Forgejo | `forgejo_metrics_enabled` (on) | service `forgejo` with the tag `metrics` (`metrics_enabled` of the forgejo module): `/metrics` with `Authorization: Bearer` from the secret `forgejo/metrics` (item `token`, optional); HTTPS for instances tagged `https` (`forgejo_tls_server_name`) | |
| Consul | `consul_metrics_enabled` (on) | service `consul-metrics` (`metrics_enabled` of the consul module): `127.0.0.1:<port>/v1/agent/metrics?format=prometheus` with the token of the secret `consul/metrics` (`agent:read`, optional) | |
| Region links | `region_link_metrics_services` (`[]`, off) | each service of the list, one scrape job per service, named after the service, so its metrics carry `job="<service>"` (`region-link-metrics` and `region-link-out-metrics` for the two groups of the [region-link module](../region-link/README.md) with `metrics_enabled`): Envoy's `/stats/prometheus`, the only path its metrics listener serves | |
| PostgreSQL | `postgres_metrics_enabled` (on) | `postgresql` receiver (OpenObserve's documented way) for every instance of the catalog service `postgres` on the node, as the role `monitoring` (`pg_monitor`) with the password of `postgres/monitoring` (optional) | the monitoring role of the postgres module |
| The collector | `self_metrics_enabled` (on) | its own metrics on `127.0.0.1` and a dynamic port | |

The sources that need another module's option cost nothing when it is off: no
service, no target. Secrets marked optional may be missing; the scrape then
fails with an authentication error instead of holding up the collector.

**Discovery** uses the Prometheus receiver's `nomad_sd_configs` against the
local agent (`nomad_address`), one per namespace of `discovery_namespaces`
(`["default"]`; add the namespaces of your NATS, Forgejo, Consul and
region-link jobs), authenticated with the collector's workload identity (`identity { file
= true }`, the file `secrets/norca_token`, sent as `Authorization: Bearer`; a workload identity may read the
service registrations of any namespace). PostgreSQL is found with
`nomadService` in the template of the configuration, which sees only the
namespace of the job: run the postgres module in the same namespace (it is in
the same namespace as OpenObserve in cluster mode anyway). A changed instance
re-renders the configuration and reloads the collector (SIGHUP).

**PostgreSQL TLS** (`postgres_tls`): the `postgresql` receiver's default
without a `tls` block is `sslmode=require`, which fails against a server
without TLS (OpenObserve's troubleshooting page warns about it); the module
sets it explicitly:

| `postgres_tls` | postgres module | receiver |
| --- | --- | --- |
| `none` (default) | `tls_mode = "none"` | `tls: {insecure: true}` (`sslmode=disable`) |
| `require` | any TLS | `insecure_skip_verify: true` (`sslmode=require`: encrypted, not verified) |
| `verify-ca` | `tls_mode = "mtls"` | `insecure_skip_verify: true` plus the trust bundle as `ca_file` (`sslmode=require` with a root certificate, which lib/pq checks like `verify-ca`): the CA is verified, the name can't be (the receiver connects to the address and refuses `server_name_override`) |

## OTLP for the applications

With `otlp_enabled` (default) every collector listens on the node address
(`host_network`) on `otlp_grpc_port` (4317) and `otlp_http_port` (4318), the
services `<job>-otlp-grpc` and `<job>-otlp-http`. Applications send to the
collector of their own node:

```hcl
env {
  OTEL_EXPORTER_OTLP_ENDPOINT = "http://${attr.unique.network.ip-address}:4318"
  OTEL_EXPORTER_OTLP_PROTOCOL = "http/protobuf"
  OTEL_SERVICE_NAME           = "${NORCA_JOB_NAME}"
}
```

The receiver has no authentication and no TLS: keep the ports on the private
network (`host_network`) and away from the public interface. Traces, metrics
and logs go through `memory_limiter`, `resource` (adds `host.name` and
`norca.node.id` where missing) and `batch` to OpenObserve.

## Agents in the OTLP mode

With `nomad_otlp_enabled = true` every collector runs a second OTLP receiver,
`otlp/agent`, for the Norca agent of its node: **gRPC on
`127.0.0.1:<nomad_otlp_port>` (4317), plain text, reachable from the node
only**. It is the default target of the agent's `otlp` block, and plain text
to a loopback address is the agent's default, so `telemetry { otlp {} }` is
enough. Then:

- the Prometheus scrape of the agent is off (`nomad_metrics_enabled` is
  ignored) and the agents need no `prometheus` block;
- `nomad_address` still serves the discovery of the other sources;
- the receiver of the applications on the node address (`otlp_enabled`)
  stays as it is;
- the agent's OTLP goes through the same processors to OpenObserve; the
  agent sets `host.name` and `norca.node.id` itself.

The metric names differ by mode: OTLP keeps the dots of the agent's names
(`norca.server.rpc.request`), the scrape gives the Prometheus form
(`norca_server_rpc_request`). Dashboards and alerts follow the mode.

**Servers without a client.** The collector is a system job and runs only on
client nodes (of its `node_pool` and `datacenters`). An agent on a node
without a collector, a server-only node in particular, still sends to
`127.0.0.1:4317` by default; the export then fails, which the agent logs at
most once a minute and counts in `norca.agent.otlp.export_errors`. Give such
a node either

1. **a collector on the host** that listens on `127.0.0.1:4317` and forwards
   to the backend, or
2. **a direct endpoint** in its `otlp` block: an OTLP/gRPC receiver reached
   over TLS, authenticated with headers and/or a client certificate (the
   receivers of this module have neither TLS nor authentication, so this is a
   collector or backend outside the module):

   ```hcl
   telemetry {
     otlp {
       endpoint     = "otlp.example.com:4317"
       headers_file = "/etc/norca.d/otlp-headers"     # authorization=Bearer ...

       tls {
         ca_file   = "/etc/norca.d/tls/otlp-ca.pem"
         cert_file = "/etc/norca.d/tls/otlp-client.pem" # mTLS, optional
         key_file  = "/etc/norca.d/tls/otlp-client-key.pem"
       }
     }
   }
   ```

The same holds for clients outside the node pool of the collector.

## Export and TLS

The exporter `otlp_http/openobserve` sends to
`<scheme>://<first instance of openobserve_service>/api/<organization>`
(OpenObserve's OTLP/HTTP paths `/v1/traces|metrics|logs`), or
`openobserve_endpoint`, with HTTP basic authentication (`basicauth`
extension) as the service account of the ingest secret; the organization is
its item `organization` unless `openobserve_organization` is set.

| `openobserve_tls` | Trust |
| --- | --- |
| `mtls` (default) | The collector's health service has `mtls { mode = "app" }`: the client issues the collector a workload certificate and the **trust bundle of the region** (`secrets/mtls/bundle.pem`), renewed and rotated automatically. The exporter verifies OpenObserve's workload certificate against it, for the name `openobserve_server_name` (default `<openobserve_service>.service.<namespace>.norca`, the name the openobserve module's certificate carries) while connecting to the address of the catalog. The collector itself serves no TLS. |
| `secret` | the CA of `openobserve_ca_secret_path` (item `ca`) |
| `system` | the system CAs of the image (a public certificate) |
| `none` | plain HTTP (`tls_mode = "none"` of the openobserve module) |

**Renewals and CA rotations** (`mtls`, and `postgres_tls = "verify-ca"`): the
collector reads `ca_file` only when it loads its configuration (in v0.162.0
`reload_interval` reloads certificates and keys, not the CAs of a client), and
it uses only the bundle, not its own certificate. The mtls block therefore sets
`change_mode = "signal"`, `change_signal = "SIGHUP"`, `change_on = "bundle"`:
when a CA joins the trust bundle (a rotation in this region), the client sends SIGHUP and the collector rebuilds its pipelines with the
new bundle, as for a changed configuration; renewals of its own certificate
change nothing. Since module version 0.1.1; before, a CA rotation made the
exports fail until the collector restarted.

## Variables

| Variable | Default | |
| --- | --- | --- |
| `job_name` | `""` | empty: the name of the release; the namespace and the region are those of the release |
| `datacenters`, `node_pool`, `constraints` | `["*"]`, `""`, `[]` | which nodes get a collector |
| `image`, `image_digest` | `docker.io/otel/opentelemetry-collector-contrib:0.162.0`, `""` | |
| `resources` | `{cpu = 200, memory = 256}` | per node; `memory_limiter` at 80 % |
| `collection_interval`, `log_level` | `30s`, `info` | |
| `otlp_enabled`, `otlp_grpc_port`, `otlp_http_port`, `host_network` | `true`, `4317`, `4318`, `""` | OTLP of the applications |
| `openobserve_service`, `openobserve_endpoint` | `openobserve`, `""` | |
| `openobserve_tls`, `openobserve_server_name`, `openobserve_ca_secret_path` | `mtls`, `""`, `""` | |
| `openobserve_organization`, `ingest_secret_path` | `""`, `openobserve/ingest` | |
| `hostmetrics_enabled`, `host_root_volume` | `true`, `hostfs` | |
| `nomad_metrics_enabled`, `nomad_address`, `nomad_ca_secret_path` | `true`, `http://127.0.0.1:4646`, `""` | the local agent (metrics and discovery) |
| `nomad_otlp_enabled`, `nomad_otlp_port` | `false`, `4317` | the OTLP mode: the agent pushes to `127.0.0.1:<nomad_otlp_port>`, no scrape of the agent |
| `discovery_namespaces` | `["default"]` | |
| `nats_metrics_enabled`, `nats_metrics_service` | `true`, `nats-metrics` | |
| `forgejo_metrics_enabled`, `forgejo_service`, `forgejo_metrics_secret_path`, `forgejo_tls_server_name` | `true`, `forgejo`, `forgejo/metrics`, `forgejo.internal` | |
| `consul_metrics_enabled`, `consul_metrics_service`, `consul_metrics_secret_path` | `true`, `consul-metrics`, `consul/metrics` | |
| `region_link_metrics_services` | `[]` | e.g. `["region-link-metrics", "region-link-out-metrics"]`; not a fixed job name (`otel-collector`, `norca`, `nats`, `forgejo`, `consul`) nor a service of another source |
| `postgres_metrics_enabled`, `postgres_service`, `postgres_user`, `postgres_secret_path`, `postgres_tls` | `true`, `postgres`, `monitoring`, `postgres/monitoring`, `none` | |
| `self_metrics_enabled` | `true` | |

The values are checked against the `validation` blocks and rules of
[`variables.hcl`](variables.hcl) before rendering; the servers check the
`validation` blocks again.

## Health checks

The `health_check` extension on a dynamic port of the node address: startup
(`GET /`, at most 2 minutes) and liveness (`GET /`, restart after 3 failures).
A system job has no deployments to wait for readiness, so there is no
readiness check.

## Limitations

- Rendered and validated by the checks of this registry, and the rendered
  configuration parsed as YAML; not yet loaded by a running collector or run
  against a live cluster.
- Only the instances on the collector's own node are scraped; components on
  nodes without a collector (another node pool) are not.
- PostgreSQL is discovered in the namespace of the job only.
- The OTLP receiver of the applications is unauthenticated plain text on the
  node address; the agents' receiver of the OTLP mode is plain text on
  `127.0.0.1` only.
- The OTLP mode does not reach agents on nodes without a collector (see
  [Agents in the OTLP mode](#agents-in-the-otlp-mode)).
- No per-process host metrics (they need root in the container).

## Outputs

Outputs: `otlp`, `otlp_grpc_ref` and `otlp_http_ref` (`service_ref()` of the OTLP services, null without OTLP), `agent_otlp_endpoint` (the agents' `endpoint` in the OTLP mode, null otherwise) and `notes`. The configuration of the collector is built line by line (`locals.hcl`); the checks of the values are rules. The job ID is `job_name`, or the release's name when empty; the namespace and the region are the release's.

## History

The module was converted from the pack `otel-collector` 0.1.2 of Norca's
earlier package manager. Version 0.1.3 changes no resource: this README, the
comments of the examples and the descriptions of the variables name Rigger's
commands and modules instead of packs.

Version 0.2.0 adds the OTLP mode (`nomad_otlp_enabled`, `nomad_otlp_port`,
the output `agent_otlp_endpoint`, the example `agent-otlp.vars.hcl`): a
receiver for the agent on `127.0.0.1` and no scrape of the agent. The agent's
Prometheus output is now the block `telemetry { prometheus { enabled = true } }`
of the agent configuration. Without the new variables the rendered job is the
one of 0.1.3.

Version 0.3.0 adds the outputs `otlp_grpc_ref` and `otlp_http_ref` (null without OTLP): a `service_ref()` of the service, for the variable of the type `service_ref` of another module. The resources are the same.

Version 0.4.0 no longer scrapes the gateways of the mtls-gateway module, which
is gone.

Version 0.4.1 adds `region_link_metrics_services`: the Envoy statistics of
the region-link module, one scrape job per service. Empty by default, so
without it the rendered job is the one of 0.4.0.
