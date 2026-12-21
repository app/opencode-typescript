# Toolchain

The image ships a TypeScript development toolchain: search tools, Node.js,
TypeScript tooling and native build tools are available out of the box. This
page is a reference for everyone who runs the image; the agent's usage guide
is baked with the configuration
([config/opencode/docs/typescript.md](../config/opencode/docs/typescript.md)).

| Area       | Tools                                                                                                      |
| ---------- | ---------------------------------------------------------------------------------------------------------- |
| Search     | `rg` (ripgrep), `fd`, `ast-grep` (`sg`)                                                                    |
| Data       | `jq`, `yq`                                                                                                 |
| Node.js    | `mise`, current Node LTS, `npm`, `pnpm`, `yarn`                                                            |
| TypeScript | `typescript` (`tsc`), `typescript-language-server`, `prettier`                                             |
| Browser    | `browse` (MCP server and local relay for the OpenCode Browse extension)                                    |
| Python     | `python3`, `uv`                                                                                            |
| Git        | `git`, `openssh-client`, `gh`, `glab`                                                                      |
| Build      | `gcc`/`g++`, `make`, `linux-headers`, `pkgconf`, `openssl-dev` (node-gyp)                                  |
| Shell      | `bash`, `shellcheck`, `shfmt`, GNU userland (`coreutils`, `findutils`, `grep`, `sed`, `gawk`, `diffutils`) |
| Misc       | `less`, `file`, `tree`, `curl`, `xz`, `unzip`, `zip`, `tzdata`                                             |

System tools are the GNU versions, not BusyBox applets, so commands that rely
on GNU flags work as expected.

## Node.js

Node is managed by [mise](https://mise.jdx.dev). The Node LTS current at
build time is installed at image build time (recorded in `versions.json` and
in the image labels) and is the default. The build activates it with
`mise use -g`, which is what makes the shims — `node`, `tsc`, `prettier`,
`typescript-language-server`, the MCP servers — resolve in a directory that
declares no Node version of its own. `.nvmrc`, `.node-version`,
`.tool-versions` and `mise.toml` in the mounted project are honored
automatically and win over the default; a version that is not installed yet
is downloaded on demand
(on x86_64 the pinned version comes from the official musl builds at
nodejs.org, other versions and architectures use the slow
`unofficial-builds.nodejs.org` mirror). `pnpm` and `yarn` go through Corepack
(installed from npm, since Node 25 no longer ships it) and follow
`packageManager` in `package.json`.

The baked mise config trusts the configuration of the mounted projects
(`trusted_config_paths` covers `/home/opencode/projects`). A shim started
without a terminal — an MCP server such as `browse`, a language server, a
formatter — cannot answer a trust prompt, so in a project whose `mise.toml`
nobody has trusted yet it would exit with an error instead of running. Outside
the projects directory, trust a config once with `mise trust`.

## TypeScript

`typescript`, `typescript-language-server` and `prettier` are installed
globally for the pinned Node at build time. The language server is wired into
OpenCode through the baked configuration (`lsp.typescript`), covering
`.ts`, `.tsx`, `.js`, `.jsx`, `.mjs`, `.cjs`, `.mts`, `.cts`.

## Browse

`browse` is installed globally for the pinned Node as well, at the version the
workflow resolves from npm (`browse` in `versions.json`, passed as the
`BROWSE_VERSION` build arg). The npm package is a small Node launcher over a
native relay binary; npm publishes musl builds for x86_64 and arm64, so the
same install works on both architectures of the image. It needs Node 22 or
newer, so a project that pins an older Node with `.nvmrc` gets no working
`browse` shim — switch that project to a supported version when you want the
browser tools.

It is registered as a local MCP server in the baked configuration
(`mcp.servers.browse`), so every session gets the browser tools. It is not a
browser in the container: it drives a browser on the host through a browser
extension and a local relay on port 19988. Pairing, relay ports and the
`OPENCODE_BROWSER_AUTO_UPDATE=notify` the image sets are covered in
[Browser control](browser.md).

## Python

`python3` comes from Alpine and `uv` manages virtual environments and
packages. The agent does not install packages into the system interpreter.

## Installing extra packages

The user the container runs as has passwordless sudo (the policy matches
any user), so the agent can install Alpine packages when a task needs them.
Runtime installs are not persisted: they disappear with the container. Add
the package to the `Containerfile` for a permanent tool. The usage policy is
defined in the baked `AGENTS.md`; see [Security notes](security.md).
