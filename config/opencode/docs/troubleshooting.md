# Troubleshooting

In-container problems and their fixes. Host-side problems are in the
repository's `docs/troubleshooting.md`.

## Node versions

- A version requested by `.nvmrc`/`.node-version`/`.tool-versions`/`mise.toml`
  that is not installed is downloaded on demand; on non-x86_64 (or for older
  versions) this uses the slow `unofficial-builds.nodejs.org` mirror — the
  mise config has long timeouts and retries for that, so let the download
  finish instead of restarting it.
- `mise ls` shows installed versions; the pinned LTS is recorded in the image
  labels (the user can read them on the host with `docker image inspect`).
- `No version is set for shim: node` — the same error for `tsc`, `prettier`,
  `typescript-language-server` or `browse` — means the image installs a Node
  version but never activates it, so shims fail anywhere that does not declare a
  Node version. Ask the user to pull a newer image (current images run
  `mise use -g` at build time). To keep working now: run
  `mise use -g node@<version>` with a version from `mise ls node`, or add
  `.nvmrc`/`mise.toml` to the project.

## Browser (browse)

- `Connection closed: MCP server process exited with code 1` when the session
  starts the `browse` MCP server, in a project that has its own `mise.toml`:
  the shim behind `browse` cannot answer a trust prompt without a terminal.
  Configs under `/home/opencode/projects` are trusted by the baked mise config,
  so an error like this means the image predates that setting. Stopgap: run
  `mise trust` in the project directory. Outside that path, trusting a config
  is still required.
- `browse` does not start in one project but works in another: it needs Node 22
  or newer, so a project pinned to an older Node (`.nvmrc`, `.tool-versions`,
  `mise.toml`) has no working `browse` shim. Check with `node -v` and tell the
  user rather than changing their pinned version.
- `browse status` prints `Setup: not installed`: expected in this image, not a
  problem to fix. browse is baked as a pinned global package and the MCP server
  is declared in the image's own configuration, so the installer's markers are
  absent by design. Never run `browse install` here: it rewrites agent
  configurations and lets the relay update itself past the version the image
  pinned. Use the rest of `browse status` (version, updates, relay, browser) to
  diagnose.
- The browser tools answer nothing, or `browse status` says the extension is
  missing or unpaired: that is a host-side setup step (extension installed,
  relay port published and bound, browser paired with `browse pair`). Report
  what is missing instead of installing a browser in the container. Relay log:
  `~/.local/state/browse/logs/relay.log`.

## Missing tools

- The global TypeScript tooling (`tsc`, `typescript-language-server`,
  `prettier`) and the Corepack shims (`pnpm`, `yarn`) are installed for the
  pinned Node. When the project activates a different version, tools missing
  for that version are not found; add them as project devDependencies
  instead of relying on the global install.
