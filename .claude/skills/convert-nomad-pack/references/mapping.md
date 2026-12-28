# From a pack to a module: constructs and traps

Two different template languages look alike in a pack. `[[ ]]` is the template of the
pack and ends when the pack is rendered: it has no place in a module. `{{ }}` is the
template of a task and stays, because the client renders it.

## The pack

| In the pack | In the module |
| --- | --- |
| `metadata.hcl`: `app.url`, `pack.name`, `pack.description` | `module { url, name, description }`, and new: `license`, `category`, `keywords`, `requires` |
| `dependency "x"` in `metadata.hcl` | `requires { module "x" }` and a `service_ref` variable, or both modules in a stack (the skill `write-stack`). Not a child module: a child is a directory of this repository |
| variables `region`, `namespace` | gone: `rigger.region`, `rigger.namespace` |
| `job_name`, `[[ meta "pack.name" . ]]` | `coalesce(var.job_name, rigger.release)`, or `rigger.release` alone |
| `[[ var "a.b" . ]]`, `[[ (var "a" .).b ]]`, old form `[[ .<pack>.a.b ]]` | `var.a.b` |
| `[[ var "x" .<dependency> ]]` | an output of the other module, wired in a stack |
| `[[ if ]]` around an attribute | `x = cond ? value : null`: null leaves the attribute out |
| `[[ if ]]` around a block | `dynamic "x" { for_each = cond ? [1] : [] }` |
| `[[ if ]]` around a whole job or resource | `enabled = cond` in the resource |
| `[[ range ]]` | `dynamic` with `for_each`, or a `for` expression |
| `[[ define ]]` / `[[ template ]]` in `_helpers.tpl` | a local; `lib/placement` for datacenters, pool, constraints and image |
| `toStringList`, `toJson`, `toPrettyJson`, `quote` | nothing: values have types |
| `fileContents "x"` | `file("files/x")`, or a string variable when the user gives the file |
| `tpl` | HCL template syntax, or `templatefile()` with `files/x.tftpl` |
| `nomadVariable`, `nomadNamespace`, `nomadRegions` (ask the cluster while they render) | not possible: `variable_ref()` or `secret_ref()` at run time, or a variable |
| `randAlphaNum`, `genPassword`, `uuidv4`, `now` (another value at each render) | never: a secret that exists before, or a `sensitive` variable that a stack fills with `"!generate:<name>"` |
| several `*.nomad.tpl` | one `<name>.norca.hcl` for each job; a job that runs once is a `hook` |
| a template of `templates/` with another name (ACL policy, volume, Variable) | its own resource file: `.acl.hcl`, `.volume.hcl`, `.var.hcl` |
| `outputs.tpl` | `outputs.hcl`: `service`, `service_ref`, and `notes` as a heredoc |

**A name that does not exist is an empty text in a pack, not an error.** Compare every
`var` of the templates with `variables.hcl`, in both directions: a variable that no
template reads, and a read of a variable that nobody declares. Both are common faults.

## The job

| In the pack | In the module |
| --- | --- |
| `${NOMAD_PORT_x}`, `env "NOMAD_..."`, any `NOMAD_*` | `NORCA_*` with the same rest; `runtime_env("NORCA_PORT_x")` in an expression |
| `${attr...}`, `${meta...}`, `${node...}` in an attribute | stays as it is; `$${...}` as the text of a default |
| constraint on `${attr.nomad.version}` | gone: `requires { norca = ">= ..." }` |
| constraint on `${attr.consul.version}` | gone, when the service is in the native catalog |
| `service` without `provider` | `provider = "nomad"` |
| `check { type = "script" }` or `"grpc"` | `http` or `tcp`. The native catalog has no others, and only a server refuses them: `rigger module validate` does not |
| a job without a check | add checks with `role` |
| `connect { sidecar_service }` | needs Consul. Native: `mtls` in the service, with `mode = "app"` or `"sidecar"` |
| `{{ range service "x" }}` | `service_address()` or `service_addresses()` |
| `{{ key "x" }}` | a variable of the module, or a `kv_entry` |
| `vault { }` with `{{ with secret "kv/data/x" }}` | `secret_access` in the group, and a `secret` block of the task or `secret_ref()` |
| credentials of a dynamic Vault engine | a `secret` block with `engine` and `role` |
| a password in a variable with a default | the path of a secret (`widget = "secret-path"`), no default for the password |
| `artifact` without a checksum | with `options { checksum = "sha256:..." }` |
| a block of a newer Nomad (`action`, `disconnect`, `numa`, `schedule`, `ui`, `vault { role }`) | the job specification of Norca decides. Look there for what serves the same need |

## Storage and network

| In the pack | In the module |
| --- | --- |
| `mount { type = "volume" }`, a named Docker volume | a host volume of the client (`volume`, `volume_mount`). A Docker volume needs `volumes.enabled` on the client, and its data is on one node without the scheduler knowing it |
| `volumes = ["/srv/x:/data"]`, a path of the host | the same: a host volume |
| `volumes = ["local/x.conf:/etc/x.conf"]` | may stay: it is in the directory of the task. Better is an argument that names `/local/x.conf` |
| an init task that calls `chown` | say in the README who must own the directory. Keep the task only when the image can't do it |
| `/var/run/docker.sock`, `privileged`, `pid_mode = "host"` | the client refuses it without a permission. Ask first whether the software needs it. If it does, say so in the prerequisites and the security part |
| `network_mode = "host"` with a static port | a port that is mapped (`to`), dynamic, or static when users need a fixed one. The host network only when the software tells its peers the address that it binds to |
| `127.0.0.1` between tasks of a group | works in `network { mode = "bridge" }` and on the host network. Without a mode, each container has its own network |
| the image `x:latest`, or without a tag | a release at least two weeks old, with an `image_digest` variable |
| `cpu`, `memory` | from the documentation of the software, not from the pack |

## Task templates

- The first render runs before Variables and secrets are fetched. An `else` branch that
  fails stops every start of the task. Without an `else`, the template waits.
- `secret_ref()` and `variable_ref()` quote the value for the format around them. Text
  with holes does not: a password with `"` or `#` breaks a hand-written file.
- `perms = "0400"` and `uid` for a file with a secret, and `secrets/` as its directory.
- `change_mode = "restart"` on all instances of a cluster restarts them all at once
  when a secret changes. Use `noop` or a signal there, and say in the README how the new
  value is taken over.
