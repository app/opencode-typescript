# Security notes

## Trust model

- OpenCode never runs as root: in every documented mode it is the image's
  built-in user, uid/gid 1000 (Podman maps it onto your host user with
  `--userns=keep-id:uid=1000,gid=1000`; Docker runs it as your host UID with
  `--user "$(id -u):$(id -g)"`; the k8s manifest pins `runAsUser: 1000`).
  That user has passwordless sudo; the policy is broad by design
  (`NOPASSWD: ALL`) and constrained by the usage rules in the baked
  `AGENTS.md`. The home and mise directories are world-writable inside the
  image so any `--user` can write to them. Container root maps to a subuid
  on the host (rootless Podman) or to root in the pod (Kubernetes). Treat
  the container as the security boundary: the agent can effectively do
  anything the container can.
- The baked permissions allow the agent to `edit` files, run `shell`
  commands, and `webfetch` URLs without prompts, so it works autonomously.
  Only mount projects and tokens the agent is allowed to touch.
- The container runs the agent, not your desktop: do not mount sensitive
  host directories (SSH agent, cloud credentials) unless the task needs them.

## Secrets

- Secrets live only on the host or on the state volume: the runtime env file
  (`chmod 600`), the calling environment, a Kubernetes `Secret`, or a
  connected account (`opencode auth login`). Nothing secret is baked into the
  image; the image ships the documented template
  (`/home/opencode/.env.example`) instead.
- Every process in the container, including the agent, sees the forwarded
  variables. A forge token (`GH_TOKEN`, `GITLAB_TOKEN`, `FORGEJO_TOKEN`) is
  usable by the agent for anything that token can do — prefer a dedicated
  token with the minimum scopes.
- The `OPENCODE_PASSWORD` (or the generated one printed to the log) protects
  the HTTP API with Basic auth in server mode. Keep the log private when the
  password is generated.
- The state volume (`/home/opencode/.local`) holds provider credentials, the
  session database and the browse relay state (relay identity, relay token and
  the per-browser pairing keys); treat it as sensitive.
- Never commit a `.env` file. The `env-setup` skill keeps the agent from
  writing secrets into the repository and reminds about `chmod 600`.

## Network

- In server mode the server listens on `0.0.0.0` inside the container. Expose
  the port only to the networks that need it (host port, `ClusterIP` service,
  or a `LoadBalancer` with authentication in front). The default TUI mode does
  not listen on any port.
- Pairing links are single-use and expire in 5 minutes; web sessions last
  30 days and are revoked when the password changes.
- The browse relay listens on `127.0.0.1:19988` inside the container, which no
  other machine can reach. It is bound to `0.0.0.0` (through
  `OPENCODE_BROWSER_RELAY`) only so that a published host port can reach it: the
  launcher publishes it on `127.0.0.1`, never on the LAN, and browse exposes the
  extension link on the open bind, not its HTTP API. The relay still requires a
  one-time pairing code per browser plus the relay token from the state volume
  for every request, but the link is not encrypted by browse — do not publish
  the port on a network you do not trust, and note that `--network=host`
  publishes it on the LAN.
- A paired browser is the agent's access to that browser profile: it can open
  and change what your logged-in profile can. browse keeps the agent to tabs it
  opened or tabs you lend it, and its `allowedOrigins` and `readOnly` tab
  options are guardrails, not a data boundary. Pair a profile you trust the
  agent with, and revoke a browser with `browse pair --revoke <browser>` when
  you no longer want it connected. See [Browser control](browser.md).
