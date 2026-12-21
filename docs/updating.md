# Updating

How versions are chosen and how image releases work.

## Rolling latest

The image always builds with the current upstream versions — there is nothing
to update on the host:

- **OpenCode**: `scripts/resolve-versions.sh` pages through the tag list of
  `ghcr.io/anomalyco/opencode` (anonymous GHCR token, `Link` header
  pagination) and keeps the newest semver tag, ignoring prereleases and
  moving tags.
- **Node LTS**: the newest entry with a truthy `lts` in
  `https://nodejs.org/dist/index.json` that the
  `unofficial-builds.nodejs.org` mirror already has a `linux-arm64-musl`
  build for. That mirror publishes a new Node release a few days after
  nodejs.org does, and the arm64 half of the image installs Node from it,
  so the script walks back to older LTS releases until one is available
  and logs a warning when it skips a newer one. If the mirror cannot be
  reached, resolution fails instead of guessing.
- **npm globals** (`typescript`, `typescript-language-server`, `prettier`):
  whatever is published on build day.
- **browse** (the MCP server for browser control): the registry's
  `dist-tags.latest` for `@opencode/browse` on `registry.npmjs.org`. Unlike the
  other npm globals it is pinned to that resolved version through the
  `BROWSE_VERSION` build arg, and the relay is told not to update itself inside
  the container, so the installed version always matches the record (see
  [Browser control](browser.md)).

The workflow resolves them on every run (push to `main`, the daily schedule,
or `workflow_dispatch`) and rebuilds the image. The documented run commands
carry `--pull always`, so starting a container uses the newest published build
(a tag comparison costs about a second when nothing changed); `docker image
inspect` prints the versions of the build you are running.

The launcher is not part of the image — it comes from this repository, so
`git pull` is what updates it. When a launcher default changes what the
container sees, it says so rather than quietly moving you onto different state:
the state volume default is `opencode-typescript-state` now (it was
`opencode-state-<user>`, and before that a shared `opencode-state`), and the
first start on the new name prints a note while the old volume still exists.
What lives on that volume and how to override the name:
[Mounts](usage.md#mounts).

## Image tags

| Tag                                        | Meaning                                      |
| ------------------------------------------ | -------------------------------------------- |
| `latest`                                   | the newest published build                   |
| `oc-<opencode-version>-node<node-version>` | the exact toolchain combination, for pinning |
| `<YYYYMMDD>`                               | the build date                               |

Run the version that was current when you read the docs, or pin:

```bash
docker pull ghcr.io/app/opencode-typescript:oc-2.3.0-node26.13.1
```

`docker image inspect` prints the pinned versions from the image labels.

## Pin updates in the repository

`versions.json` records the last resolved toolchain combination. The
`update-pins` job opens a pull request (branch
`chore/update-pinned-versions`) whenever the resolved versions differ from
the file, and auto-merges it. The file is a record, not a build input: the
daily schedule rebuilds and republishes the image with the versions it
resolves, so new pins land without any manual step.

## Building locally

For a one-off build with a specific upstream version:

```bash
docker build \
  --build-arg OPENCODE_VERSION=2.3.0 \
  --build-arg NODE_VERSION=26.13.1 \
  --build-arg BROWSE_VERSION=0.5.1 \
  -t opencode-typescript:local .
```

The `Containerfile` never hardcodes versions, so the workflow remains the
source of truth.
