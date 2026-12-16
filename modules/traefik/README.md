<!--
SPDX-FileCopyrightText: 2026 Norca contributors
SPDX-License-Identifier: MPL-2.0
-->

# traefik

[Traefik Proxy](https://traefik.io/traefik/) (MIT) as the edge router of a
Norca region: the entrypoints are the ports open to the outside, the routes
come from the tags of the services in Norca's native catalog and from static
configuration, the certificates from the built-in secret store. The official
image is used unchanged; the module ships no Traefik code.

Needs Norca 0.3.0 or later (the entrypoint table of the install form and the
`item_options` of the variables).

## What it deploys

**Job `traefik`** (name: `job_name`), group `traefik`, task `traefik` (docker):

- `job_type = "service"`: `count` instances (default 2), one per node
  (`distinct_hosts`); `"system"`: one on every node of the `node_pool` and
  `datacenters`, e.g. the edge nodes behind DNS round robin or an external
  load balancer;
- a static port per entrypoint, on the node itself (`network_mode = "host"`,
  the default: client addresses stay visible, UDP works) or mapped into the
  allocation's network (`"bridge"`), optionally on a client host network
  (`host_network`, e.g. the public interface);
- the admin entrypoint `traefik` on `admin_port` (8080) with `/ping`, the
  health check of the service `<job>`, and optionally the dashboard
  (`dashboard`) and Prometheus `/metrics` (`metrics`). Keep it closed to the
  outside;
- a service `<job>-<entrypoint>` per entrypoint (tags `entrypoint` and the
  protocol), for an external load balancer or DNS.

## Entrypoints

The entrypoints are a table on the **Entrypoints** tab of the install form
(name, port, protocol, redirect), or the `entrypoints` variable:

| protocol | Use |
| --- | --- |
| `http` | HTTP/1.1, WebSocket, gRPC without TLS (h2c) |
| `https` | the same over TLS with the certificates of the TLS tab; HTTP/2 and gRPC by ALPN |
| `tcp` | raw TCP: databases, message brokers, TLS passthrough by SNI |
| `udp` | UDP: DNS, syslog, game servers |

`redirect_to` on an `http` entrypoint names an `https` entrypoint that all its
requests are redirected to (301). The default is `web` (80, redirected) and
`websecure` (443). Names are letters, digits, `-` and `_`; the name `traefik`
and the `admin_port` are taken; a port is used once (TCP and UDP alike, as
Nomad reserves both).

```hcl
entrypoints = [
  { name = "web", port = 80, protocol = "http", redirect_to = "websecure" },
  { name = "websecure", port = 443, protocol = "https" },
  { name = "postgres", port = 5432, protocol = "tcp" },
]
```

**The ACME HTTP-01 challenge.** A certificate authority asks for
`/.well-known/acme-challenge/<token>` over http, on port 80. With
`acme_challenge = true` the redirect of an http entrypoint leaves that path
out: it becomes a router of the dynamic configuration
(`!PathPrefix(...)`, with a priority above every other router of the
entrypoint) instead of the redirection of the entrypoint, and the service
that answers the challenge, the [norca-acme](../norca-acme) module, routes
the path by its catalog tags. Everything else is redirected as before.

## Certificates from the secret store

Every secret of `tls_certificates` holds one certificate: the item `cert`
(PEM, with the chain) and the item `key` (PEM) (`tls_cert_item`,
`tls_key_item`), in the namespace of the job. Traefik picks the certificate
by the SNI name of a connection; `tls_default_certificate` (default: the
first one) serves the connections without a match. Secret paths take
letters, digits, `-`, `_`, `~` and `/` (no dots: `traefik/certs/example-com`).
The job grants its task read access to these secrets (`secret_access`), so
whoever installs the module needs `read-secret` on them.

```shell
norca secret put traefik/certs/example-com cert=@fullchain.pem key=@privkey.pem
```

```hcl
tls_certificates = ["traefik/certs/example-com", "traefik/certs/example-org"]
tls_min_version  = "VersionTLS12"
```

The certificates are rendered as PEM content into the dynamic configuration
`secrets/dynamic/tls.yml` of the allocation; Traefik watches the directory, so
a renewed certificate (`norca secret put` again) is applied without a restart.
A missing secret fails the template: the allocation does not start with a
wrong certificate. Without certificates the `https` entrypoints serve
Traefik's self-signed default certificate.

## Routing

**Services of the catalog** (`catalog_enabled`, the Nomad provider of Traefik
on Norca's native catalog): a service of the `catalog_namespaces` is routed
when it has the tag `traefik.enable=true` (or every service with
`exposed_by_default`), with the usual Traefik tags:

```hcl
service {
  name     = "app"
  port     = "http"
  provider = "nomad"
  tags = [
    "traefik.enable=true",
    "traefik.http.routers.app.rule=Host(`app.example.com`)",
    "traefik.http.routers.app.entrypoints=websecure",
  ]
}
```

Only healthy instances are routed where the clients that run Traefik have
`client { native_service_discovery { default_healthy_only = true } }`: it is
`false` by default, and a lookup then returns every instance of a service,
the ones that fail their checks too (the standbys of several
[norca-acme](../norca-acme/README.md#several-instances) instances among
them). Traefik reads the catalog through the task API socket of its
allocation with its workload identity, which can read the services of its
own namespace; for the other namespaces bind a policy with `read-job` to the
job (the output of the module prints it). `nomad_address` points it at an
agent address instead; a lookup there returns every instance, whatever the
setting of the client.

**Static configuration** (`dynamic_config`, the **Routing** tab): routers,
services and middlewares in Traefik's dynamic configuration (YAML of the file
provider), for backends outside the catalog. It is applied without a restart
and is not interpolated by the job's templates.

## mTLS to the backends

With `mtls`, Traefik gets a workload certificate of Norca's native mTLS (the
admin service has an `mtls` block in app mode). For every backend of
`mtls_backends` the module writes a servers transport `mtls-<name>` that presents
the certificate, trusts the trust bundle of the region, and checks that the backend's certificate carries the DNS name
`<service>.service.<namespace>.norca`. The client renews the certificate and
Traefik applies it without a restart.

```hcl
mtls = true

mtls_backends = [
  { name = "api", service = "api" },                       # namespace of the job
  { name = "billing", service = "billing", namespace = "finance" },
]
```

A backend in app mode serves TLS with its own workload certificate and
requires a client certificate; its route uses the transport by its tags:

```hcl
tags = [
  "traefik.enable=true",
  "traefik.http.routers.api.rule=Host(`api.example.com`)",
  "traefik.http.services.api.loadbalancer.server.scheme=https",
  "traefik.http.services.api.loadbalancer.serversTransport=mtls-api@file",
]
```

The backend decides with the service intentions of its namespace; Traefik's
source service is the service named after the job:

```shell
norca service intention create -allow traefik api
norca service intention create -namespace finance -allow default/traefik billing
```

HTTP backends only (also gRPC and WebSocket over HTTPS); TCP routes keep their
own TLS settings. Turning `mtls` on or off replaces the allocations.

## Examples

[`examples/`](examples) of the module, each with the static configuration
of a common case:

| File | Case |
| --- | --- |
| `web.vars.hcl` | a website over HTTPS: 80 redirects to 443, a certificate of the secret store, two backends with an active health check, security headers, compression |
| `websocket.vars.hcl` | WebSocket (`wss://`): the Upgrade passes through by itself; a sticky cookie keeps a client on its backend |
| `grpc.vars.hcl` | gRPC: TLS (HTTP/2 by ALPN) at Traefik, plaintext HTTP/2 (`h2c://`) to the backends, gRPC health checks |
| `tcp.vars.hcl` | raw TCP: PostgreSQL on its own entrypoint, TLS passthrough by SNI on 443, a UDP entrypoint (DNS) |
| `mtls.vars.hcl` | native mTLS to a backend: Traefik's workload certificate, a servers transport, the backend's tags and intention |

```shell
norca secret put traefik/certs/example-com cert=@fullchain.pem key=@privkey.pem
norca rigger install <checkout>/modules/traefik -name traefik -f <checkout>/modules/traefik/examples/web.vars.hcl
```

## Variables

| Variable | Default | |
|---|---|---|
| `job_type`, `count` | `service`, `2` | `system`: one per node of the node pool |
| `datacenters`, `node_pool`, `constraints` | `["*"]`, `""`, `[]` | placement (the edge nodes) |
| `image`, `image_digest` | `docker.io/library/traefik:v3.7.16`, `""` | the official image |
| `entrypoints` | `web` (80 → 443), `websecure` (443) | name, port, protocol, redirect_to |
| `acme_challenge` | `false` | leave `/.well-known/acme-challenge/` out of the redirect, for the norca-acme module |
| `network_mode`, `host_network` | `host`, `""` | where the ports are bound |
| `admin_port`, `dashboard`, `metrics` | `8080`, `false`, `false` | the admin entrypoint |
| `tls_certificates`, `tls_default_certificate` | `[]`, `""` | secrets with the items cert and key |
| `tls_min_version` | `VersionTLS12` | |
| `mtls`, `mtls_backends` | `false`, `[]` | native mTLS to the backends |
| `catalog_enabled`, `catalog_namespaces`, `exposed_by_default` | `true`, `["default"]`, `false` | routing by service tags |
| `dynamic_config` | `""` | static routes (YAML) |
| `log_level`, `access_log` | `INFO`, `false` | |
| `resources` | 200 MHz, 256 MB | |

## Install

From the global registry, synced once in the region:

```shell
norca rigger registry sync global
norca operator api -X PUT /v1/rigger/install <<'EOF'
{"Release": "traefik", "Registry": "global", "Module": "norca/traefik", "Version": "~> 0.3",
 "ValuesJSON": {"tls_certificates": ["traefik/certs/example-com"]}}
EOF
norca rigger release status traefik
```

In a stack the module is `source = "norca/traefik"`. From a checkout of this
registry, with the values of an example, as in [Examples](#examples).

Outputs: `service`, `service_ref` (a `service_ref()` of the admin entrypoint), `entrypoints` and `notes`. The checks of the entrypoints and mTLS backends are rules. The configuration files are built from lists of lines. The job ID is `job_name`, or the release's name when empty; the namespace and the region are the release's.

## History

The module was converted from the pack `traefik` 0.3.0 of Norca's earlier
package manager. Version 0.3.1 changes no resource: this README, the
comments of the examples and the descriptions of the variables name Rigger's
commands and modules instead of packs. Version 0.3.2 writes the condition
of the form for the count as a condition (`show_if = "job_type ==
\"service\""`): 0.3.1 wrote it in the form of the packs, which the install
form did not read (Rigger now warns of it). The resources are the same.

Version 0.4.0 adds the output `service_ref`: a `service_ref()` of the service, for the variable of the type `service_ref` of another module. The resources are the same.

Version 0.4.2 changes no resource: the comments of the example `acme`
install with `norca rigger install`, as the rigger program no longer talks
to a cluster.
