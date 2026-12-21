# opencode-typescript

[![Build](https://github.com/app/opencode-typescript/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/app/opencode-typescript/actions/workflows/build.yml)
[![Last build](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fapp%2Fopencode-typescript%2Fstatus%2Fstatus.json)](https://github.com/app/opencode-typescript/actions/workflows/build.yml)

A container image that runs [OpenCode](https://opencode.ai) for TypeScript
development. Nothing to install: one run command from your project directory
and the agent is working — the TUI opens inside the container. Building
something that runs in a browser? The agent drives your real one: it clicks
through the UI you just wrote, reads console errors, screenshots the page.

## Quick start

From the project directory you want the agent to work in:

Podman:

```bash
podman run -it --rm --pull always --name "opencode-$$" --userns=keep-id:uid=1000,gid=1000 \
  -v "$PWD:/home/opencode/projects/$(basename "$PWD")" \
  -v opencode-state-$(id -un):/home/opencode/.local \
  --detach-keys="ctrl-],ctrl-q" \
  ghcr.io/app/opencode-typescript:latest
```

Docker (the same, with `--user` instead of `--userns`):

```bash
docker run -it --rm --pull always --name "opencode-$$" --user "$(id -u):$(id -g)" \
  -v "$PWD:/home/opencode/projects/$(basename "$PWD")" \
  -v opencode-state-$(id -un):/home/opencode/.local \
  --detach-keys="ctrl-],ctrl-q" \
  ghcr.io/app/opencode-typescript:latest
```

Building for the browser? Add `-p 127.0.0.1:19988:19988` and
`-e OPENCODE_BROWSER_RELAY=0.0.0.0` to either command — 19990 instead of 19988
if that port is taken — then install the OpenCode Browse extension and run
`browse pair` in the container: the agent works in your real browser, in the
tabs and logins you already have ([Browser control](docs/browser.md)).

For two-way clipboard support between the TUI and the host, install kitty
(Linux) or iTerm2 (macOS) — see [Usage](docs/usage.md#terminal).

The TUI opens on OpenCode's free built-in model — start typing, no key needed.
Other models: connect OpenRouter with the TUI's `/connect` command, see
[Installation](docs/installation.md).

To pass secrets, add `--env-file` with a file of `NAME=value` lines (or
`-e NAME=value` for one). Common variables, full list in
[Passing secrets](docs/usage.md#passing-secrets):

| Variable             | Purpose                               |
| -------------------- | ------------------------------------- |
| `OPENROUTER_API_KEY` | API key for OpenRouter models         |
| `GH_TOKEN`           | GitHub token for git and the `gh` CLI |
| `OPENCODE_PASSWORD`  | server password (server mode only)    |

## The image

- **Browser control, for web apps.** The `browse` MCP server is built in, so
  the agent checks its own work in a real browser: clicks through your UI,
  reads console and network output, screenshots the result, uses the logins you
  already have — see [Browser control](docs/browser.md).
- **TypeScript toolchain.** Current Node LTS via mise, TypeScript and the
  TypeScript language server, Prettier, pnpm/yarn, git and the usual agent
  tooling — see [Toolchain](docs/toolchain.md).
- **Rolling latest.** Rebuilt and published to GHCR on every push and on a
  schedule, always with the current upstream OpenCode, Node LTS and browse
  versions. Tags: `latest`, `oc-<opencode-version>-node<node-version>`,
  `<YYYYMMDD>`; `--pull always` above keeps a start current — [Updating](docs/updating.md).
- **Multi-arch.** `linux/amd64` and `linux/arm64`: on Apple Silicon the engine
  pulls the arm64 variant and the image runs natively.
- **Non-root.** The agent never runs as root: on Podman the image's uid 1000
  mapped onto your host user, on Docker your host UID, with restricted sudo.

## Three kinds of users

- A human in the TUI — the image default, as in the quick start above.
- A human in the web UI — server mode plus the pairing flow.
- An external agent — server mode plus the HTTP API (Basic auth, username
  `opencode`); its entry point is [AGENTS.md](AGENTS.md).

Server mode is an explicit command (`opencode serve --hostname 0.0.0.0 --port
4096`): [Usage](docs/usage.md), [Access](docs/api.md), [Kubernetes](docs/kubernetes.md).

## Documentation

| Document                                   | Contents                                                          |
| ------------------------------------------ | ----------------------------------------------------------------- |
| [Installation](docs/installation.md)       | Requirements, the first run, more models, the optional launcher   |
| [Usage](docs/usage.md)                     | Running the container, mounts, passing secrets, command overrides |
| [Access](docs/api.md)                      | TUI, web UI and the HTTP API for agents, Basic auth, OpenAPI      |
| [Kubernetes](docs/kubernetes.md)           | Deployment, Service and Secret examples for server mode           |
| [Toolchain](docs/toolchain.md)             | Installed tools, Node.js and mise, installing extra packages      |
| [Browser control](docs/browser.md)         | For web apps: the agent drives your real browser, pairing, ports  |
| [Architecture](docs/architecture.md)       | Repository layout, the image, the GitHub Actions pipeline         |
| [Updating](docs/updating.md)               | How versions are resolved and how image releases work             |
| [Security notes](docs/security.md)         | Trust model and secret handling                                   |
| [Troubleshooting](docs/troubleshooting.md) | Common errors and fixes                                           |
