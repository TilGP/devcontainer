# tools/

Host-side helper and in-container shims that let the devcontainer use a small,
allowlisted set of host commands (1Password CLI, `open`).

| File | Runs on | Role |
|---|---|---|
| `command-bridge` | macOS host | Proxy server. Executes allowlisted requests on the host. |
| `op-wrapper` | container | Shim mounted as `/usr/local/bin/op`. |
| `open-wrapper` | container | Shim mounted as `/usr/local/bin/open` **and** `/usr/local/bin/xdg-open`. |
| `osascript-wrapper` | container | Shim mounted as `/usr/local/bin/osascript` (allowlisted `display dialog` only). |

## Why

- A Linux container cannot reach the macOS 1Password desktop-app socket, so the
  real `op` cannot do biometric auth in there.
- Opening a URL or a folder from inside the container should happen on the host
  (default browser, Finder).

## Architecture

```
 container                                   macOS host
 ─────────                                   ──────────
 op / open / xdg-open  (shims)
   │  one JSON line over TCP + token
   ▼
   COMMAND_BRIDGE_ADDR  ───────────────►  command-bridge  (127.0.0.1:<port>)
   (127.0.0.1 with --net=host,               │ validates, allowlists
    else host.docker.internal)               ├─► op …            (1Password app, Touch ID)
                                             └─► /usr/bin/open … (browser / Finder)
   ◄───────────── JSON reply (exit, stdout, stderr) ───────────────┘
```

`start-dev-container` wires it up on every launch (unless `COMMAND_BRIDGE=false`
or `--no-bridge`): it runs `command-bridge ensure`, mounts the shims read-only,
mounts the token directory at `/run/command-bridge`, and sets
`COMMAND_BRIDGE_ADDR`. It also prints a short status summary.

## Usage (inside the container)

```bash
# Resolve secret references from an env-file, run the command in the container
op run --env-file=.env -- ./my-service

# Allowlisted read-style subcommands run on the host
op read "op://vault/item/field"
op item get "My Item"        # also: item list, document get, vault list/get
op inject < template         # stdin only; -i/-o are rejected
op whoami

open https://example.com     # default browser on the host (http/https only)
open .                       # directory -> opens in Finder
open ./README.md             # file -> revealed in Finder, never executed
xdg-open https://example.com # same as open
```

Relative env-file paths work because the project is mounted at the same
absolute path on host and container.

## Security model

The container is **untrusted**: any process in it can read the token. So the
bridge never runs a command line supplied by the client; it only accepts typed
requests and builds the host command itself.

- Listens on `127.0.0.1` only; every request needs the token
  (constant-time compare).
- The token is regenerated on every bridge start (`client/token`, mode 0600) and
  reaches the container as a read-only directory mount, not an env var, so it is
  not in `docker inspect` or the host process list. A restarted bridge's new
  token is visible to running containers without a restart.
- Paths (env-files, `open` targets) must resolve (symlinks followed) under a
  registered **root**: the directories mounted into the container (workdir, git
  root, `$PROJECTS_DIR`). Roots are registered by `ensure --root DIR` and stored
  in `roots`.
- The container's environment is not forwarded to host processes, except
  `OP_ACCOUNT`, `OP_FORMAT`, `OP_ISO_TIMESTAMPS`, and variables referenced as
  `$VAR` in an env-file (never `DYLD_*`, `LD_*`, `OP_*`, `PATH`, …).
- Limits: 32 MB request, 5 min per `op` call, 8 concurrent requests.
- Every request and every denial is logged (arguments, never secret values).

What remains possible by design: reading secrets with the allowed `op`
commands. With `COMMAND_BRIDGE_REAUTH=true` (default) each `op` call needs a
fresh biometric prompt. Don't enable the bridge in containers that run code you
don't trust, and keep reauth on.

## Protocol

One request per TCP connection: a single JSON line, the server replies with a
single JSON line and closes.

Every request carries `"token"`. Request types:

| `type` | Fields | Behaviour |
|---|---|---|
| `ping` (`"ping": true`) | – | Health check; replies `{ok, reauth, log}`. Used by `ensure`. |
| `exec` | `op_args`, `stdin_b64`, `env` | Run an allowlisted `op` subcommand. |
| `resolve_env` | `env_files`, `env` | Resolve env-files via host `op run` (see below). |
| `open` | `targets` | Open URLs / folders on the host. |
| `dialog` | `message`, `giving_up_after` | Show a macOS `System Events` dialog on the host (returns `timeout` or `dismissed`). |

Replies: `{"exit", "stdout_b64", "stderr_b64"}` or `{"error": "..."}`.

### `exec` allowlist

Allowed: `read`, `inject`, `whoami`, `item get`, `item list`, `document get`,
`vault list`, `vault get`, `completion`, `__complete`, `__completeNoDesc`, and
`--version`. The subcommand must come first (no leading flags). Rejected flags:
`--out-file`/`-o`, `--in-file`/`-i`, `--config`, `--file-mode`, `--session`
(they read/write host files or change op's config). `op inject` therefore takes
its template on stdin only.

### `resolve_env` and how `op run` works

`op run --env-file=.env -- cmd` must run `cmd` **in the container**, so the shim
splits the job:

1. `op-wrapper` parses `--env-file` flags (only `--env-file` and `--no-masking`
   are supported), makes the paths absolute, and sends `resolve_env`.
2. The bridge validates the files are under a root, then runs on the host:
   `op run --env-file=… --no-masking -- /bin/sh -c <printer> …`. The "printer"
   is a fixed POSIX-sh snippet that prints `NAME\0VALUE\0` for each variable the
   env-file defines, using the values `op` resolved. Biometric auth happens here.
3. The shim reads those pairs, adds them to its own environment, and `exec`s
   `cmd` locally.

Secrets therefore exist only in the container process that runs `cmd` (and
briefly in the reply). The container never chooses what runs on the host.

### `open`

Targets are `http(s)://…` URLs (→ default browser) or existing paths under a
root. A directory opens in Finder; a file, or a directory with an extension
(possible `.app`/bundle), is only **revealed** (`open -R`), never opened or
executed. Other URL schemes (`file:`, `javascript:`, app schemes) and all flags
are rejected. `xdg-open` is the same shim, so Linux tools that call it work too.

## Reauth per call

With `COMMAND_BRIDGE_REAUTH=true` the bridge starts each host `op` in its own
session (`setsid`). 1Password derives its terminal authorization from the
session leader, so every call gets a new Touch ID prompt instead of reusing the
bridge's ~10-minute session. Changing the setting restarts the bridge on the next
launch.

## Lifecycle

The bridge stops itself when no devcontainer (docker label `devcontainer=true`)
has been running for `COMMAND_BRIDGE_IDLE_TIMEOUT` seconds (default 120; `0`
disables). It polls `docker ps` every few seconds; the grace period covers the
launcher starting the bridge just before `docker run`. The next launch starts it
again (with a new token). The stop is logged as `IDLE …` then `STOPPED …`.

## Operating the bridge

```bash
tools/command-bridge ensure [--root DIR]...   # start if needed, print info
tools/command-bridge serve                    # run in the foreground
tools/command-bridge stop
```

`ensure` is idempotent. It reuses a healthy bridge and restarts it when the
reauth setting or log path changed. It only ever kills a stale
`command-bridge` process on the port; anything else holding the port is left
alone with an error (set `COMMAND_BRIDGE_PORT`).

State in `~/.config/command-bridge/` (override with `COMMAND_BRIDGE_DIR`):

| File | Purpose |
|---|---|
| `client/token` | Current token (mounted read-only into containers) |
| `roots` | Registered path roots, one per line |
| `port`, `bridge.pid` | Port and pid of the background server |
| `bridge.log` | Log (path configurable with `COMMAND_BRIDGE_LOG`) |

Settings (`settings.env`): `COMMAND_BRIDGE=auto|true|false`,
`COMMAND_BRIDGE_REAUTH`, `COMMAND_BRIDGE_LOG`, `COMMAND_BRIDGE_IDLE_TIMEOUT`. Default port is 17790
(`COMMAND_BRIDGE_PORT` to change).

## Extending

To expose another host command, add a new request `type` in
`command-bridge` that validates its input strictly (allowlist, root-checked
paths, no client-supplied flags or environment) and builds the host command
itself, then add a small shim that sends it and mount the shim in
`start-dev-container`. Don't add a generic "run this command" request.

## Troubleshooting

- `cannot reach command-bridge`: relaunch the container (or run
  `tools/command-bridge ensure`) and check `bridge.log`.
- `unauthorized`: the container reads the token from `/run/command-bridge/token`;
  make sure that mount exists (relaunch with `--restart`).
- `env-file not under a directory mounted into the container`: the file is
  outside the workdir, git root and `$PROJECTS_DIR`, or is a symlink pointing out
  of them.
- `op` prompts never appear: the 1Password desktop app must be unlocked with
  *Settings → Developer → Integrate with 1Password CLI* enabled.
