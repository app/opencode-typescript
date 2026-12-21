# Architecture

Repository layout, the image, and the GitHub Actions pipeline.

## Layout

```text
.
├── AGENTS.md                         # instructions for agents working on this repository
├── bin/opencode-ts                   # launcher: thin wrapper over podman/docker
├── Containerfile                     # OpenCode image + toolchain, built-in non-root user (uid 1000)
├── .env.example                      # runtime env template (copied into the image)
├── versions.json                     # pinned toolchain versions (updated by the bot PR)
├── .github/workflows/build.yml       # build, publish, smoke test, pin updates
├── scripts/
│   ├── check-docs.sh                 # checks the consumer doc examples and the canonical API block
│   └── resolve-versions.sh           # resolves the current OpenCode, Node LTS and browse versions
├── config/
│   ├── bin/entrypoint.sh             # git identity, forge credentials, browse relay bind, cd into the project, exec "$@"
│   ├── gitconfig                     # generic gitconfig for the non-root user
│   ├── mise/config.toml              # mise settings (musl, slow-mirror timeouts, trusted project configs)
│   ├── sudoers.d/opencode            # passwordless sudo policy (any user in the container)
│   └── opencode/                     # copied to /home/opencode/.config/opencode
│       ├── opencode.jsonc            # permissions, the browse MCP server, the TypeScript LSP (no model pinned)
│       ├── AGENTS.md                 # agent instructions (public, no personal data)
│       ├── docs/                     # agent guides baked with the configuration
│       │   ├── workspace.md
│       │   ├── typescript.md
│       │   └── troubleshooting.md
│       └── skills/env-setup/SKILL.md # offers the env template when runtime variables are missing
├── k8s/
│   ├── deployment.yaml
│   ├── service.yaml
│   └── secret.example.yaml
├── docs/                             # detailed documentation
└── README.md
```

## Image

`Containerfile` extends `ghcr.io/anomalyco/opencode:<version>` with the
[toolchain](toolchain.md) and a non-root `opencode` user (uid/gid 1000 by
default, overridable with `--build-arg UID=... --build-arg GID=...`). The
documented run commands make the image's user the caller's: Podman maps it
onto the host user with `--userns=keep-id:uid=1000,gid=1000`, Docker
overrides it with `--user "$(id -u):$(id -g)"`, so files created by the agent
keep host ownership either way. The home and mise directories are
world-writable inside the image so that any user the container runs as can
write to them (the container is a single-user trust boundary). The layers
are ordered by change frequency, rarest first, so the build cache keeps the
expensive toolchain and Node install intact while the frequently edited
configuration is copied near the bottom. The upstream version, the Node LTS version and the browse version are build
args supplied by the workflow; they are never hardcoded and are recorded as
image labels (`org.opencode-typescript.opencode`,
`org.opencode-typescript.node`, `org.opencode-typescript.browse`).

The image bakes configuration, not secrets:

- `config/opencode/` → `/home/opencode/.config/opencode/` (autonomous
  permissions, the browse MCP server, the TypeScript LSP, the `env-setup`
  skill, the `AGENTS.md` policy and the agent guides in `docs/`; no model or
  provider is pinned —
  the session runs on OpenCode's free built-in models until the user connects
  OpenRouter);
- `config/gitconfig` → `/home/opencode/.gitconfig` (generic identity);
- `.env.example` → `/home/opencode/.env.example` (the runtime env template);
- `config/bin/entrypoint.sh` → `/usr/local/bin/entrypoint.sh` (git identity
  from the environment, forge git credentials from `GH_TOKEN`,
  `GITLAB_TOKEN`, `FORGEJO_TOKEN` when set, the browse relay bind from
  `OPENCODE_BROWSER_RELAY` when set, a `cd` into the single mounted
  project when there is one, then `exec "$@"`).

The default command is the interactive TUI: `docker run -it ... image` opens
a session with no OpenCode installation on the host, in the mounted project
(the entrypoint `cd`s into it when it is the only project mount). The server
(`opencode serve --hostname 0.0.0.0 --port 4096`) is started explicitly —
the k8s deployment and the CI smoke test pass it as the container command.
See [Usage](usage.md) and [Access](api.md).

## CI pipeline

`.github/workflows/build.yml` runs on push to `main`, on a daily schedule, and
on demand (`workflow_dispatch`):

1. The job runs `scripts/check-docs.sh`, which checks the consumer doc
   examples and keeps the canonical API block in `AGENTS.md` and `docs/api.md`
   identical, then `scripts/resolve-versions.sh` resolves the latest stable
   OpenCode tag from the upstream GHCR image, the newest Node LTS that
   `unofficial-builds.nodejs.org` has a `linux-arm64-musl` build for, and the
   latest stable `@opencode/browse` from the npm registry (see
   [Updating](updating.md)).
2. Buildx builds `linux/amd64` and `linux/arm64` — the arm64 half emulated
   with QEMU on the amd64 runner — and pushes a single multi-arch image to
   GHCR with the tags `latest`, `oc-<opencode>-node<node>` and `<YYYYMMDD>`;
   the engine picks the variant, so an Apple Silicon Mac runs the arm64
   image natively. The layer cache lives in a separate
   `opencode-typescript-buildcache` GHCR repository.
3. A smoke test asserts that the image default stays the TUI, starts the
   server explicitly, waits for `GET /api/info` with Basic auth, checks
   the reported version, checks that the pinned Node is the active default and
   that its global shims run, checks that the `browse` binary runs at the pinned
   version on the built architecture and that the baked configuration declares
   the MCP server, and verifies that the agent guides are baked in —
   on both architectures, the arm64 run under QEMU.
4. The `update-pins` job re-resolves the versions and, when they differ from
   `versions.json` in the repository, opens a pull request updating the pins
   (`peter-evans/create-pull-request`) and auto-merges it. See
   [Updating](updating.md).
