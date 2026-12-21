# Usage

Running the container: the TUI, the server mode, mounts, and secrets.

## Open the TUI (default)

The default command is the interactive TUI inside the container. From the
project directory:

Podman:

```bash
podman run -it --rm --pull always --name "opencode-$$" --userns=keep-id:uid=1000,gid=1000 \
  -v "$PWD:/home/opencode/projects/$(basename "$PWD")" \
  -v opencode-typescript-state:/home/opencode/.local \
  --detach-keys="ctrl-],ctrl-q" \
  ghcr.io/app/opencode-typescript:latest
```

Docker (the same, with `--user` instead of `--userns`):

```bash
docker run -it --rm --pull always --name "opencode-$$" --user "$(id -u):$(id -g)" \
  -v "$PWD:/home/opencode/projects/$(basename "$PWD")" \
  -v opencode-typescript-state:/home/opencode/.local \
  --detach-keys="ctrl-],ctrl-q" \
  ghcr.io/app/opencode-typescript:latest
```

Both commands name the container explicitly, `opencode-<PID>` — `opencode-`
plus the PID of the process that ran the command, so several containers can
run side by side without a name collision. A running container is found the
same way (Docker: the same command with `docker ps`):

```bash
podman ps --format "table {{.ID}}\t{{.Status}}\t{{.Names}}\t{{.Ports}}" | grep opencode
```

No server, no published port, and nothing installed on the host. The
`--pull always` in these commands keeps the rolling image current: every start
compares the tag with the registry and downloads only what changed, which costs
about a second when nothing did. Drop the flag, or pass `--pull missing`, to
start offline from the local image (see
[Troubleshooting](troubleshooting.md#the-container-does-not-start-and-mentions-the-registry)).
The project
directory is mounted read-write at `/home/opencode/projects/<name>`; when it
is the only project mount, OpenCode starts inside it, so the TUI opens your
project directly. If you have a `.env` file (see
[More models](installation.md#more-models-optional)), add `--env-file .env`
to the command. The optional [launcher](installation.md#the-launcher-optional)
wraps exactly this.

## Terminal

The TUI is a full-screen app, so copying between the TUI and the host
clipboard goes through your terminal. Standard terminals (GNOME Terminal on
Ubuntu, Terminal.app on macOS) work, but copying is limited. For full
two-way clipboard access, install:

- **kitty** on Linux — the clipboard works out of the box.
- **iTerm2** on macOS — enable _Settings → General → Selection →
  "Applications in terminal may access clipboard"_.

## Start the server (web UI, HTTP API)

Server mode is an explicit command on top of the same image:

```bash
podman run -d --rm --pull always --name "opencode-$$" --userns=keep-id:uid=1000,gid=1000 -p 4096:4096 \
  -v "$PWD:/home/opencode/projects/$(basename "$PWD")" \
  -v opencode-typescript-state:/home/opencode/.local \
  --env-file .env \
  ghcr.io/app/opencode-typescript:latest \
  opencode serve --hostname 0.0.0.0 --port 4096
```

The same works with Docker (with `--user "$(id -u):$(id -g)"` instead of
`--userns`); drop `-d` and add `-it` for a foreground run. To stop the
server, stop the container: `podman stop <name>` (Docker: `docker stop
<name>`), where `<name>` is the name from the `ps` command above; with
`--rm` the container is removed once it stops. The
[launcher](installation.md#the-launcher-optional) equivalent is
`OPENCODE_TS_RUN_ARGS="-p 4096:4096" opencode-ts serve
--hostname 0.0.0.0 --port 4096`.

To open the [web UI](api.md#web-ui), create a pairing link from inside the
running container:

Podman:

```bash
name="$(podman ps --format '{{.Names}}' | grep '^opencode-' | head -n1)"
podman exec -it --detach-keys="ctrl-],ctrl-q" "$name" opencode pair
```

Docker:

```bash
name="$(docker ps --format '{{.Names}}' | grep '^opencode-' | head -n1)"
docker exec -it --detach-keys="ctrl-],ctrl-q" "$name" opencode pair
```

and open the printed link in a browser. The [HTTP API](api.md#http-api-agents)
is available under Basic auth on the same port.

## Control a browser (optional)

The image ships the browse MCP server, so the agent can drive a browser on your
host. Two things are needed: reach the relay from that browser, and pair the
browser once. Publish the relay port on the host loopback and let the
entrypoint bind the relay inside the container:

```bash
podman run -it --rm --pull always --name "opencode-$$" --userns=keep-id:uid=1000,gid=1000 \
  -v "$PWD:/home/opencode/projects/$(basename "$PWD")" \
  -v opencode-typescript-state:/home/opencode/.local \
  --detach-keys="ctrl-],ctrl-q" \
  -p 127.0.0.1:19988:19988 \
  -e OPENCODE_BROWSER_RELAY=0.0.0.0 \
  ghcr.io/app/opencode-typescript:latest
```

The launcher wraps the same flags as `opencode-ts --browse` and picks the
published host port itself: the first free one of 19988 and 19990-19997, the
ports the browser extension probes (`OPENCODE_TS_BROWSE_PORT` pins it). It
publishes that port one to one and pins `OPENCODE_BROWSER_PORT` to the same
number inside the container, because browse signs the port into the pairing
proof. The extension, the pairing code and the relay variables
(`OPENCODE_BROWSER_RELAY`, `OPENCODE_BROWSER_PORT`,
`OPENCODE_BROWSER_AUTO_UPDATE`) are covered in
[Browser control](browser.md) and in `.env.example`.

## Mounts

| Host path                          | Container path                   | Purpose                                                                          |
| ---------------------------------- | -------------------------------- | -------------------------------------------------------------------------------- |
| your project directory             | `/home/opencode/projects/<name>` | the agent's working project; OpenCode starts inside it when it is the only mount |
| `opencode-typescript-state` volume | `/home/opencode/.local`          | credentials, the session database and browser pairing state, one per image       |

- User mapping: `--userns=keep-id:uid=1000,gid=1000` (Podman) runs the agent
  as the image's built-in user, uid/gid 1000, mapped onto your host user, so
  files it creates — in the project and on the state volume — are uid 1000 in
  the container and yours on the host. Docker has no user mapping, so its
  commands pass `--user "$(id -u):$(id -g)"` instead, which runs the agent as
  your host UID with the same ownership outcome.
- `--detach-keys="ctrl-],ctrl-q"` (in every command above) moves the
  engine's detach sequence off the default `ctrl-p ctrl-q`, which would
  swallow the TUI's `ctrl-p` command palette key.
- Earlier versions of this image kept their state under other volume names:
  first a single shared `opencode-state` (with permissions only uid 1000 could
  write), then one per host user, `opencode-state-<user>`. The commands above use
  `opencode-typescript-state`: the name says which image the state belongs to and
  does not depend on the host user. The older volumes are simply not used
  anymore, and `opencode-ts` prints a note the first time it starts on the new
  name while your old volume still exists. To keep that state, run the launcher
  with `OPENCODE_TS_STATE=opencode-state-$USER`, or mount that volume in a plain
  run command. Otherwise credentials are re-added with `/connect` and the browser
  pairs again with `browse pair`; remove a volume you no longer need with
  `podman volume rm <name>` (or the Docker equivalent).
- One state volume per image assumes one host user runs it: the files on the
  volume belong to whoever wrote them first. On a shared machine give each user a
  volume of their own — mount `opencode-typescript-state-$USER` in the commands
  above, or set the same name through `OPENCODE_TS_STATE`.
- Mount sibling projects read-only with extra `-v` mounts under
  `/home/opencode/projects/`, for example
  `-v ../frontend:/home/opencode/projects/frontend:ro` (the launcher's
  `-r` flag wraps this). With several project mounts, OpenCode starts at
  the projects root; open a specific one by appending its directory to the
  run command: `opencode /home/opencode/projects/frontend`.
- For Kubernetes, see [Kubernetes](kubernetes.md) instead.

## Passing secrets

Secrets are never baked into the image; they are passed at runtime:

```bash
--env-file path/to/env            # one NAME=value per line
-e OPENROUTER_API_KEY=...         # or individual variables
```

The OpenRouter key is optional (the free built-in models need no key); to
connect, use the TUI's `/connect` command (see
[Installation](installation.md#more-models-optional)) — the stored account
wins over the environment.

By convention the file lives in the project directory (`.env`); the optional
[launcher](installation.md#the-launcher-optional) finds it on its own. The
template documenting every variable lives in the repository root
(`.env.example`) and inside the image at `/home/opencode/.env.example`.
Variable reference:

| Variable                                     | Required         | Purpose                                                              |
| -------------------------------------------- | ---------------- | -------------------------------------------------------------------- |
| `OPENROUTER_API_KEY`                         | no               | API key for OpenRouter models; the free built-in models need no key  |
| `OPENCODE_PASSWORD`                          | no (server mode) | server password; when empty, one is generated and printed to the log |
| `GH_TOKEN`                                   | no               | GitHub token for git over HTTPS and the `gh` CLI                     |
| `GITLAB_TOKEN`                               | no               | GitLab token for git, the `glab` CLI and the API                     |
| `GITLAB_URL`                                 | no               | self-hosted GitLab host (default `https://gitlab.com`)               |
| `FORGEJO_URL`                                | no               | Forgejo/Gitea instance URL, required for `FORGEJO_TOKEN`             |
| `FORGEJO_TOKEN`                              | no               | Forgejo token for git and the REST API                               |
| `GIT_AUTHOR_NAME` / `GIT_AUTHOR_EMAIL`       | no               | author identity for commits                                          |
| `GIT_COMMITTER_NAME` / `GIT_COMMITTER_EMAIL` | no               | committer identity for commits                                       |

When the agent is already running and a token or another variable is missing,
it can offer to copy the template into the working folder (the `env-setup`
skill). Never commit or print secrets; see [Security notes](security.md).

## Other commands

The entrypoint execs the command you pass, so any other opencode command or a
shell works — append it to the run command:

```bash
podman run -it --rm --pull always --name "opencode-$$" --userns=keep-id:uid=1000,gid=1000 \
  -v "$PWD:/home/opencode/projects/$(basename "$PWD")" \
  --detach-keys="ctrl-],ctrl-q" \
  ghcr.io/app/opencode-typescript:latest \
  opencode run "Explain this repository"
```

That is a one-shot prompt with no server. For a shell inside the container,
replace the command with `bash`.

## Logs

Podman:

```bash
name="$(podman ps --format '{{.Names}}' | grep '^opencode-' | head -n1)"
podman logs -f "$name"
```

Docker:

```bash
name="$(docker ps --format '{{.Names}}' | grep '^opencode-' | head -n1)"
docker logs -f "$name"
```

In server mode, the generated server password (when `OPENCODE_PASSWORD` is
empty) is printed here on start.
