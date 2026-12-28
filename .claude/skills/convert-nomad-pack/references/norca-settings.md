# What Norca adds: go through every row

A pack was written for another orchestrator, so it says nothing about these settings. The
*Norca* table of the inventory has a row for each question below, with one of three
answers: **set** (fixed by the module), **variable**, or **not used** and why. "The
software has no use for it" is a good answer. "The pack does not have it" is none.

The page of each block is in `norca-doc/content/docs/job-specification/<block>.md`, or in
`features/`. Read it before you use the block.

## In the job

| Question | Setting | When |
| --- | --- | --- |
| Which secrets does it read? | `secret_access` in the group (nothing is readable without it), and `secret` in the task (`env`, `file`, `change_mode`), or `secret_ref()` in a template | every password, key and token. The variable holds the path (`widget = "secret-path"`) |
| Can its credential be made for each task? | `secret` with `engine` and `role` | a client of a database or broker that has a secret engine. As an option, since the engine must exist |
| Is its traffic encrypted? | `mtls { mode = "app" }` in the `service`: certificate, key and CA in `secrets/mtls/` | the software does TLS by itself. It must read a renewed certificate again: by itself, or with `change_mode` |
| | `mtls { mode = "sidecar" }` | plain HTTP or TCP software in `bridge` mode, whose clients are in the mesh too |
| | certificate and key from a secret | clients outside the cluster, or a public name |
| When does it start, take traffic, need a restart? | `check` with `role = "startup"` and `startup_timeout`, `"readiness"`, `"liveness"` | every service. In place of `check_restart` with a long `grace` |
| What must run before it? | `service_lookup` in the task (`min`, `timeout`), or `service_address()` with `wait` | it can't start without a database, a broker or its peers. In place of a script that waits |
| How does it find its peers? | `service_addresses(..., { exclude_self = true })`, or a fixed list | see step 4 of the skill |
| How many may a drain take away? | `disruption` with `max_unavailable` or `min_healthy` (service jobs only) | a quorum, or more than one instance |
| May a job of a higher priority push it out? | `preemptible = false` in the group | it holds data, or a quorum |
| May the rebalancer move it? | `migrate { rebalance = true }` | stateless, and quick to start. Never with data on a host volume. Off without it. `migrate` counts only for a `count` above one |
| Can it follow its load? | `scaling` with `min`, `max` and a `policy` with a `check` (`norca.cpu`, `norca.memory`, `app.<name>`) | stateless instances. As a variable, off by default. Never for the members of a quorum |
| Does it show its load by itself? | `metrics` in the group, with `include` | together with `scaling` on `app.<name>`: a queue length, the requests in flight. It is not for dashboards |
| Must it be near or away from another job? | `colocate`, `separate`, with `meta { app = "..." }` as the label | a cache beside its application, replicas in different datacenters |
| What if its node is cut off? | `max_client_disconnect`, or `stop_after_client_disconnect` | the first keeps a stateless instance. The second stops a writer that must not run twice |
| What if its node is lost? | `reschedule` | with data on a host volume the replacement starts empty or nowhere: say in the README what happens |
| Who approves a new version? | `gate { approval = true }` | as a variable, for jobs whose update can lose data |
| Which token of Norca does it need? | `identity { env = true }` or `file = true`, with a `policy` that has `job_acl` | it calls the Norca API. Never a token in a variable |

## Beside the job

| Need | Resource of the module |
| --- | --- |
| Data that must outlive a node | a variable for the kind of volume: `host`, or `csi` with a `CSIVolumeRequest` object or a `volume` |
| Snapshots of a CSI volume | a `VolumeSnapshotSchedule` object. They are crash-consistent: a database also needs its own dump, as a periodic job (`modules/postgres`) |
| Rights of the job | `policy` with `job_acl`, as narrow as the calls that it makes |
| Who may connect | `network_policy`, off by default. It needs `bridge` or CNI: a group on the host network is not placed at all when a policy selects it |
| Who may connect over mTLS | `intention` |
| A certificate for a public name | a `Certificate` object, and the module `norca-acme` as its issuer |
| A DNS name | a `DNSRecord` object, and the module `norca-dns` |
| A route from outside | the tags that `modules/traefik` reads, or a `LoadBalancer` object and `modules/loadbalancer-operator` |
| A first setup that runs once | a job with `hook` (`post-install`), or a `poststart` task |
| Configuration that the application changes itself | `kv_entry` with `create_only = true` |

An object of a module like `norca-dns` is created only when a variable asks for it, and
that module is in `requires` with `when`.

## For the cluster

- **Discovery is native, and it is regional.** A service is found in its own region only.
  Do not offer peers in other regions. `modules/region-link` connects regions.
- **`requires.features`** names what the module can't do without: `secret-store`, `mtls`,
  `releases`, `release-hooks`, `custom-objects`, `native-service-catalog`. The list has no
  condition: leave out what only an option needs (`mtls` behind `tls_mode`), and name it in
  the README.
- **Permissions on the client.** Bind mounts of the host (`volumes.enabled`),
  `allow_privileged`, `allow_caps`, `allow_devices`, `allow_seccomp_profiles`,
  `allow_log_drivers` and `allow_runtimes` are off, or a short list, in the docker driver.
  Name in the README each one that the module needs, and choose a default that needs none.
- **Metrics for dashboards** are a service of their own (`<job>-metrics`) or a tag
  `metrics`, behind `metrics_enabled`, so that `modules/otel-collector` can find them. An
  exporter runs in the same group, when the software has no endpoint of its own.
- **Placement** through `lib/placement`: datacenters, node pool, constraints, image.
