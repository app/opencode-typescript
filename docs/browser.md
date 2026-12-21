# Browser control (browse)

**If you build anything that runs in a browser — a web app, a site, an admin
panel — this is the part of the image worth turning on.** The agent normally
judges its own changes by reading the source it just wrote. With browser
control it opens the page instead, clicks the button, reads the console error,
looks at the screenshot, and fixes what is actually wrong on screen.

It works through [browse](https://opencode.ai/product/browse), an MCP server
shipped in the image, and it drives a real browser: your tabs, your logins,
your browser. No browser is installed inside the container — the commands run
in a browser on your machine. Upstream guide:
[the browse README](https://github.com/anomalyco/browse).

## How it fits together

- OpenCode starts `browse mcp` (the baked configuration already declares it).
  It is an MCP server, not a JS plugin: a small process that starts a local
  relay in the container, listening on port **19988** (or the port pinned with
  `OPENCODE_BROWSER_PORT`).
- The **OpenCode Browse extension** in your browser connects to that relay and
  executes the agent's commands there, through the browser's own debugging
  protocol. The browser shows its "started debugging" bar while it works.
- The agent works in tabs it opened itself (grouped and collapsed) or tabs you
  lend it from the toolbar. When a site needs a human — a login, 2FA, a
  payment — it hands the tab back and waits for you to click **Continue**.

Two things must be true before the first use: the relay port is reachable from
your browser, and the browser is paired with the relay.

## Publish the relay

With the launcher:

```bash
opencode-ts --browse
```

That publishes the relay on the host loopback (`127.0.0.1:19988 -> container
19988` when nothing else holds that port, never the LAN) and asks the entrypoint
to bind the relay to the container interfaces. It prints the pairing reminder
before starting. The published host port is chosen for you: the launcher takes
the first free port of **19988 and 19990-19997**, which are exactly the ports the
browser extension probes, so the extension keeps finding the relay by itself.
Pin a port instead:

```bash
OPENCODE_TS_BROWSE_PORT=19944 opencode-ts --browse
```

A pinned port is used as given — if it is busy, the launcher stops rather than
silently moving it. Any port outside that set works too, but the extension will
not find it on its own: type the relay address into its options. The same
applies when another relay already holds 19988 on this machine: the extension
attaches to that one, and the launcher prints which address to enter for this
container.

With a plain `podman run` / `docker run`, add all three parts — the publication,
the bind and the relay's own port:

```bash
-p 127.0.0.1:19990:19990 -e OPENCODE_BROWSER_RELAY=0.0.0.0 -e OPENCODE_BROWSER_PORT=19990
```

The relay binds `127.0.0.1` by default, which a published container port cannot
reach; `OPENCODE_BROWSER_RELAY` is the address the entrypoint binds it to
(`0.0.0.0` inside a container; browse accepts only `0.0.0.0` and `127.0.0.1`).
`OPENCODE_BROWSER_PORT` is the port the relay listens on, and it has to be the
number the extension dials: browse signs a pairing proof over an endpoint of the
form `127.0.0.1:<port>/extension`, where the relay uses the port it listens on
and the extension the port it connects to. So the publication must be one to
one — publishing host 19990 in front of a relay on 19988 gives
`extension.rejected reason="wrong pairing code"` in
`~/.local/state/browse/logs/relay.log` and a refusal in the browser. `podman ps`
lists what every running container already publishes.
Only the extension link opens up: the relay's own HTTP API stays on loopback.
The launcher sets the variable, so pairing survives a container restart. With
`--network=host` no publication is needed, but then the relay is reachable from
the LAN too — see [Security notes](security.md).

## Pair the browser

Install the extension once (Chrome Web Store for Chrome, Edge, Brave, Arc,
Vivaldi and Chromium; Firefox is supported in beta — `browse extension` inside
the container prints the link), then pair it with this relay. Podman:

```bash
name="$(podman ps --format '{{.Names}}' | grep '^opencode-' | head -n1)"
podman exec -it --detach-keys="ctrl-],ctrl-q" "$name" browse pair
```

Docker: the same with `docker ps` and `docker exec`. The command prints a
one-time code (valid for 10 minutes). In the browser open
**Extensions → browse → Options** and expand **advanced** — the fields are below
the **This browser** block: put the code under **Pairing code** and click
**Connect**; set **Relay address** to `localhost:<port>` if you published
another port. The setup page also offers **Pair with a code** and **Connect an
agent on another computer**, which ask for the address and the code together.
Check the result:

```bash
podman exec "$name" browse status
```

Pairing state (relay identity, per-browser keys, the relay token) lives in
`~/.local/share/browse`, which is on the `opencode-typescript-state` volume — a
paired browser stays paired after the container is re-created, and only a new
browser or a removed volume needs a new code. The browser also remembers **which
port** it paired on, so a container that lands on a different published port
needs a new code: pin `OPENCODE_TS_BROWSE_PORT` to keep one address. The relay
log is `~/.local/state/browse/logs/relay.log`.

## Use it

Ask the agent for something concrete: _"open news.ycombinator.com and tell me
the top story"_. It gets tools such as `navigate`, `snapshot`, `click`, `fill`,
`screenshot`, `network`, `handoff` and `settings`; the [browse
README](https://github.com/anomalyco/browse#tools) lists them. The same
commands exist as a CLI, so the agent can also script them in its shell:

```sh
browse navigate https://example.com
browse snapshot --tab "<tab-id>"
```

## Updates

A relay normally checks for a new release hourly and installs it with
`npm install -g`. That would drift the version away from the pin this image was
built with, so the image sets `OPENCODE_BROWSER_AUTO_UPDATE=notify`: new
releases are reported in `browse status` and in the extension options, and
nothing is installed. To get the newer version, pull a newer image — the
version is resolved and pinned like the rest of the toolchain, see
[Updating](updating.md).

## Security

- The extension can do whatever your logged-in profile can. Pair a profile you
  trust the agent with; browse keeps the agent to tabs it opened, and supports
  `allowedOrigins` and `readOnly` tab options as guardrails, not as a data
  boundary.
- Every request to the relay needs the token in `~/.local/share/browse/relay-token`;
  browsers authenticate with per-browser keys exchanged through a one-time
  pairing code. Treat the state volume as sensitive
  ([Security notes](security.md)).
- The published port binds `127.0.0.1` on the host: only processes on your
  machine can reach the relay, and the connection is not encrypted by browse —
  do not expose the port to a network you do not trust.

## Kubernetes

The manifests in `k8s/` publish only the server port. To drive a browser with a
pod, add `OPENCODE_BROWSER_RELAY: "0.0.0.0"` to the pod environment (the
`Secret` or the container `env`), forward the relay port, and pair through
`kubectl`:

```bash
kubectl port-forward deploy/opencode 19988:19988
kubectl exec -it deploy/opencode -- browse pair
```

## Troubleshooting

`browse status` inside the container names the problem (no browser paired, relay
not reachable, extension out of date) and says what to do next. Its first line,
`Setup: not installed`, is expected here: it describes upstream's installer (a
`browse` in `~/.local/bin` plus the agent entries that installer writes), while
this image installs browse as a pinned global package and declares the MCP
server in its own baked configuration. What matters is the rest of the output:
the version, `Updates: notify only`, the relay's address, the connected browser.
Do not run `browse install` in a container: it rewrites agent configurations and
hands version management back to the relay, undoing the pin described in
[Updates](#updates).

Host-side failures, including the MCP server exiting at once, are in
[Troubleshooting](troubleshooting.md).

## See also

- [Toolchain](toolchain.md) — how browse is installed and versioned in the image
- [Usage](usage.md) — run commands, mounts and environment variables
- [Security notes](security.md) — trust model and state volume
- [Troubleshooting](troubleshooting.md) — common failures
