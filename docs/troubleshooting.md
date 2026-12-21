# Troubleshooting

Common errors and fixes.

## The TUI does not start or looks broken

- The TUI needs an interactive terminal: run the container with `-it`.
  Without a TTY the TUI cannot start.
- No colors or a garbled screen: `TERM` is inherited from the calling
  environment, so make sure it is set on the host (for example
  `xterm-256color`).
- The TUI talks to the local process inside the container and needs no
  password; if a provider error appears, check the OpenRouter key (below).
- The default command is the TUI; if the container starts a server instead,
  either a custom command was passed (for example by the k8s manifest) or the
  local image is stale. The documented commands pass `--pull always`, so the
  image is refreshed on start; after removing the flag (or switching to
  `--pull missing` / `never`) update it by hand:
  `podman pull ghcr.io/app/opencode-typescript:latest`, then start again.
- The TUI opens at `/home/opencode/projects` instead of your project: that
  is expected when several projects are mounted (or none). Open a specific
  project by appending its directory to the run command:
  `opencode /home/opencode/projects/<name>`.
- `ctrl-p` (the command palette) does nothing: your run command lacks
  `--detach-keys="ctrl-],ctrl-q"`. The default detach sequence of
  podman/docker is `ctrl-p ctrl-q`, so the engine waits for `ctrl-q` and
  the key never reaches the TUI. Every command in this repository carries
  the flag; alternatively set `detachKeys` in your engine's client config
  file.
- Copying between the TUI and the host clipboard is limited in standard
  terminals: use kitty (Linux) or iTerm2 (macOS), see
  [Terminal](usage.md#terminal).

## State from an earlier run is gone

- Sessions, credentials and browser pairing live on the state volume. Its name
  changed to `opencode-typescript-state` (it was `opencode-state-<user>`, and
  before that a shared `opencode-state`), so a start after an update can open a
  new, empty volume while the old one still holds everything. `podman volume ls`
  shows both; `opencode-ts` prints a note when it notices the old volume and the
  new one does not exist yet. To keep the old state, run the launcher with
  `OPENCODE_TS_STATE=<old name>` — in a plain run command, mount that volume
  instead. To start fresh: `/connect` restores credentials, `browse pair`
  re-pairs the browser.
- Nothing else persists outside the volume: the container is recreated on every
  start, so installed packages and files under the home directory go away with
  it. Keep work in the mounted project directory.

## The container does not start and mentions the registry

- With `--pull always` (the default in every documented command) the engine
  contacts GHCR before the container starts, so an offline machine or a network
  that blocks the registry stops the start even when the image is already local.
  Use `--pull missing` (pull only when the image is absent) or `--pull never` to
  start from the local image; the launcher takes the same values through
  `OPENCODE_TS_PULL`.
- Repeated failures that look like a "too many requests" error are the
  anonymous pull quota of the registry. Authenticate once
  (`podman login ghcr.io`, with a token that has `read:packages`) and the
  comparison runs against the authenticated quota instead.

## The server does not respond (server mode)

- Server mode is an explicit command: the container must be started with
  `opencode serve --hostname 0.0.0.0 --port 4096` (the k8s manifest and the
  CI smoke test do this; the image default is the TUI).
- Check the container is running and the port is published — the `Names`
  column is the container name (used in the commands below, see
  [Usage](usage.md#logs)):
  `podman ps --format "table {{.ID}}\t{{.Status}}\t{{.Names}}\t{{.Ports}}" | grep opencode`
  (Docker: the same with `docker ps`), and the `-p 4096:4096` flag.
- The server binds `0.0.0.0:4096` inside the container; without the port
  publication the host cannot reach it.
- Give it a few seconds on first start, then check the log for the
  `server listening on http://0.0.0.0:4096` line: find the container name in
  [Usage](usage.md#logs), then `podman logs -f <name>`.
- In Kubernetes, the pod must be `Ready` (TCP probe) and the Service must
  select `app: opencode`; `kubectl port-forward svc/opencode 4096:4096`.

## Authentication errors (HTTP 401, server mode)

- The username is always `opencode`; only the password changes.
- When `OPENCODE_PASSWORD` is empty, the server generated a password and
  printed it to the container log on start (find the name in
  [Usage](usage.md#logs), then `podman logs -f <name>`; in Kubernetes:
  `kubectl logs deploy/opencode`).
- Pairing links for the web UI do not use the password at all; the browser
  session is created through the one-time link.

## No model or provider errors

- A 401/"missing API key" from OpenRouter means the container has no OpenRouter
  key: neither `OPENROUTER_API_KEY` in the environment nor a connected
  account. Connect once in the TUI with `/connect` (the key is stored on
  your `opencode-typescript-state` volume), or set the variable in the env file
  (or the
  Kubernetes Secret) and restart with `--env-file` / the updated Secret.
- Without any key the TUI opens on a free built-in model and the agent
  answers without a key. For more models, connect OpenRouter (see
  [Installation](installation.md#more-models-optional)).
- When the agent is running and another variable (for example a forge token)
  is missing, the `env-setup` skill offers to copy the template from
  `/home/opencode/.env.example` into the working folder.

## Git operations fail

- Git over HTTPS is preconfigured by the entrypoint from the tokens in the
  container environment: `GH_TOKEN` (GitHub, via `gh auth setup-git`),
  `GITLAB_TOKEN` (+ `GITLAB_URL`) and `FORGEJO_TOKEN` (+ `FORGEJO_URL`).
  Check that the token for the host you push to is set.
- Commits are signed with the `GIT_AUTHOR_*` / `GIT_COMMITTER_*` variables or
  the baked generic identity; set the variables in the env file.
- Permission denied on files in the project (the agent cannot create, edit
  or commit): the run command must carry the user mapping —
  `--userns=keep-id:uid=1000,gid=1000` (Podman) or `--user "$(id -u):$(id -g)"`
  (Docker), so files it writes are owned by your host user (every command in
  [Usage](usage.md) includes it). A state volume created by an older image
  needs a one-time removal first (Usage, Mounts).

## The browser tools do not work (browse)

- **The session has no browser tools:** the MCP server is loaded when the
  session starts, so restart the TUI (or reload the MCP servers) after pulling
  a newer image. `opencode mcp list` shows the `browse` server and its state.
- **`Connection closed: MCP server process exited with code 1`** in a project
  that has its own `mise.toml`: the shim behind `browse` cannot answer a trust
  prompt without a terminal. The image trusts configs under
  `/home/opencode/projects` (`trusted_config_paths` in the baked mise config),
  so this means the image predates that setting — pull a newer image. As a
  stopgap, run `mise trust` in the project directory inside the container. The
  same message appears when the image activates no default Node version — see
  [`No version is set for shim`](#no-version-is-set-for-shim-node-or-tsc-prettier-browse).
- **`browse status` starts with `Setup: not installed`:** expected in this image,
  not a failure. That line describes upstream's installer, which manages a
  `browse` in `~/.local/bin` and writes the agent entries itself; this image
  installs browse as a pinned global package and ships the MCP entry in its baked
  configuration. Do not run `browse install` in the container — it rewrites agent
  configurations and lets the relay update itself, which undoes the version pin.
  The state that matters is the rest of the output.
- **`browse status` reports no browser paired:** install the OpenCode Browse
  extension and run `browse pair` in the container, then enter the code in the
  extension options. Pairing survives container restarts (it lives on the state
  volume), so a fresh code is only needed for a new browser or a new volume.
- **The extension cannot reach the relay:** the relay binds `127.0.0.1` unless
  the run command sets `OPENCODE_BROWSER_RELAY=0.0.0.0` (the launcher's
  `--browse` flag does), and the port must be published —
  `-p 127.0.0.1:19988:19988`. The extension probes only ports 19988 and
  19990-19997 by itself and prefers the first of them: for any other host port,
  or when another relay answers on 19988, enter the relay address in its options
  (the **advanced** section of the options page, or **Connect an agent on another
  computer**). `podman ps` / `docker ps` shows which container holds the port.
- **Pairing is refused and the relay log says
  `extension.rejected reason="wrong pairing code"`:** the port number is signed
  into the pairing proof, so the relay's listening port and the port the
  extension dials have to be the same number. Publishing `-p 127.0.0.1:19990:19988`
  breaks exactly this: the relay answers on 19988 while the extension dials 19990. Publish one to one and pin the relay's port with
  `-e OPENCODE_BROWSER_PORT=19990`; the launcher does both by itself. A used-up
  or expired code reads the same way — `browse pair` prints a fresh one, valid
  once for ten minutes.
- **The agent drives the wrong browser relay** (several containers running): one
  extension attaches to one relay, preferring 19988. To drive another container,
  set the extension's **Relay address** to that container's published port —
  `opencode-ts --browse` prints the address when it had to pick a port other
  than 19988, and `browse pair --list` inside the container shows what is
  attached to it.
- **`browse` does not run at all in one project:** it needs Node 22 or newer. A
  project pinned to an older Node with `.nvmrc` has no working `browse` shim.
- The relay log is `~/.local/state/browse/logs/relay.log` (on the state volume).
  Details: [Browser control](browser.md).

## `No version is set for shim: node` (or `tsc`, `prettier`, `browse`)

Only in images built before the pinned Node was activated: `mise install`
downloads a Node version but nothing names it as the default, so a shim used in
a directory that declares no Node version cannot resolve one and exits with an
error. Pull a newer image; to work around it on an older one, add
`.nvmrc`/`mise.toml` to the project or run `mise use -g node@<version>` inside
the container (`mise ls node` prints what is installed). How the default is set
now: [Toolchain](toolchain.md#nodejs).

## In-container problems

The agent inside the container follows its own guide, baked at
`/home/opencode/.config/opencode/docs/` (source:
[config/opencode/docs/](../config/opencode/docs/)): Node version downloads,
global tooling and other in-container issues. Ask the agent, or read the guide
in the repository.

## The image looks stale

- Pull the tag you expect: `docker pull ghcr.io/app/opencode-typescript:latest`
  and compare the labels with the current pins in `versions.json`.
- To force a new build without waiting for the schedule, run the
  `Build` workflow from the repository's Actions page.
