# OpenCode image for TypeScript development.
#
# The upstream OpenCode version, the Node LTS version and the browse MCP
# server version are resolved by the GitHub Actions workflow on every run and
# passed as build args. Do not hardcode versions here: versions.json in the
# repository is the pinned record, and the workflow is the source of truth for
# what gets built.
#
# Secrets are never baked in. The runtime env template is copied to
# /home/opencode/.env.example for the env-setup agent skill.
#
# Layers are ordered by change frequency, rarest first: the toolchain and the
# Node install stay cached across edits, and the frequently changed
# configuration is copied near the bottom.
ARG OPENCODE_VERSION
ARG NODE_VERSION
ARG BROWSE_VERSION

FROM ghcr.io/anomalyco/opencode:${OPENCODE_VERSION}

ARG UID=1000
ARG GID=1000
ARG OPENCODE_VERSION
ARG NODE_VERSION
ARG BROWSE_VERSION

# Recorded in the image for `docker image inspect` and troubleshooting.
LABEL org.opencode-typescript.opencode="${OPENCODE_VERSION}" \
      org.opencode-typescript.node="${NODE_VERSION}" \
      org.opencode-typescript.browse="${BROWSE_VERSION}"

# Toolchain for a TypeScript developer: GNU userland, git and the GitHub
# CLI, search tools, JSON/YAML, a minimal Python, and the native build tools
# needed by node-gyp. bash must come before mise: its npm wrapper needs it.
RUN echo "Installing Alpine packages..." \
 && apk add --no-cache \
      bash \
      coreutils \
      findutils \
      grep \
      sed \
      gawk \
      diffutils \
      procps-ng \
      tzdata \
      less \
      file \
      tree \
      xz \
      unzip \
      zip \
      git \
      openssh-client \
      curl \
      jq \
      yq-go \
      ripgrep \
      fd \
      ast-grep \
      python3 \
      uv \
      build-base \
      linux-headers \
      pkgconf \
      openssl-dev \
      mise \
      github-cli \
      glab \
      shellcheck \
      shfmt \
      sudo \
 && ln -sf /usr/bin/ast-grep /usr/local/bin/sg \
 && addgroup -g "${GID}" opencode \
 && adduser -u "${UID}" -G opencode -h /home/opencode -D -s /bin/bash opencode \
 && mkdir -p /home/opencode/projects \
             /home/opencode/.cache \
             /home/opencode/.config \
             /home/opencode/.local/share/opencode \
             /home/opencode/.local/state/opencode \
             /opt/mise \
 && chown -R "${UID}:${GID}" /home/opencode /opt/mise \
 && git config --system --add safe.directory '*'

# Passwordless sudo lets the agent install Alpine packages for the current
# session, whatever UID the container runs as (run commands pass
# --user or --userns=keep-id:uid=1000,gid=1000). The usage policy lives in
# config/opencode/AGENTS.md.
COPY config/sudoers.d/opencode /etc/sudoers.d/opencode
RUN chmod 0440 /etc/sudoers.d/opencode && visudo -cf /etc/sudoers

# Only the mise config is needed for the Node install. The rest of the baked
# configuration is copied afterwards so editing it does not invalidate the
# Node layer.
COPY --chown=${UID}:${GID} config/mise/ /home/opencode/.config/mise/

USER ${UID}:${GID}
ENV HOME=/home/opencode \
    SHELL=/bin/bash \
    PATH=/opt/mise/shims:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    MISE_DATA_DIR=/opt/mise \
    MISE_CONFIG_DIR=/home/opencode/.config/mise \
    MISE_ALL_COMPILE=false \
    MISE_NODE_COMPILE=false \
    MISE_NODE_FLAVOR=musl \
    MISE_NODE_MIRROR_URL=https://unofficial-builds.nodejs.org/download/release/ \
    COREPACK_ENABLE_DOWNLOAD_PROMPT=0 \
    UV_LINK_MODE=copy \
    NPM_CONFIG_UPDATE_NOTIFIER=false \
    NPM_CONFIG_FUND=false

# nodejs.org publishes musl builds for x86_64, so install the Node LTS from
# there when possible. Other architectures fall back to the unofficial-builds
# mirror, which is also the runtime mirror for on-demand versions.
#
# `mise use -g` then activates that version by recording it in the baked mise
# config. This is not optional: `mise install` only downloads a version, and
# while nothing names it, every shim outside a project that declares Node
# itself — `node`, `tsc`, `prettier`, `typescript-language-server`, an MCP
# server such as `browse` — fails with "No version is set for shim". A global
# config entry keeps the documented behavior: the pinned LTS is the default,
# and `.nvmrc`, `.node-version`, `.tool-versions` or `mise.toml` in a project
# still take precedence over it.
RUN if [ "$(apk --print-arch)" = "x86_64" ]; then \
      MIRROR=https://nodejs.org/dist/; \
    else \
      MIRROR=https://unofficial-builds.nodejs.org/download/release/; \
    fi \
 && echo "Downloading Node ${NODE_VERSION} (musl)..." \
 && MISE_CACHE_DIR=/tmp/mise-cache MISE_NODE_MIRROR_URL="$MIRROR" mise install node@${NODE_VERSION} \
 && rm -rf /tmp/mise-cache \
 && mise use -g "node@${NODE_VERSION}"

# TypeScript tooling at the versions published on build day. Node 25 and
# newer no longer ship corepack, so install it from npm; it provides the
# pnpm and yarn shims that honor "packageManager" in package.json.
RUN echo "Installing TypeScript tooling..." \
 && mise exec node -- npm install -g corepack typescript typescript-language-server prettier \
 && mise exec node -- corepack enable \
 && mise reshim \
 && rm -rf /home/opencode/.npm

# The browse MCP server lets the agent drive the user's real browser through
# the OpenCode Browse extension. It is an MCP server, not a JS plugin: the
# npm package is a Node launcher over a native relay binary, and npm publishes
# musl builds for x86_64 and arm64, so it runs on Alpine. The version comes in
# as a build arg like the rest of the toolchain; `browse --version` fails the
# build if the binary does not run on this architecture.
#
# The relay would otherwise update itself hourly with `npm install -g`, which
# would drift the installed version away from the pinned record in
# versions.json and from the documentation. The environment setting keeps it
# at the version this image was built with and only reports new releases.
RUN echo "Installing the browse MCP server..." \
 && mise exec node -- npm install -g "@opencode/browse@${BROWSE_VERSION}" \
 && rm -rf /home/opencode/.npm \
 && mise reshim \
 && browse --version
ENV OPENCODE_BROWSER_AUTO_UPDATE=notify

# World-writable permissions for the mise data directory, applied here rather
# than at the bottom: /opt/mise only changes with the Node, TypeScript and
# browse layers above, so this heavy layer stays cached across
# configuration-only edits.
RUN chmod -R a+rwX /opt/mise

# Bake the OpenCode configuration into the image. Secrets are not stored
# here: they are passed at runtime through environment variables. The
# entrypoint ships with mode 0755 in git and COPY keeps it.
USER 0
COPY --chown=${UID}:${GID} config/opencode/ /home/opencode/.config/opencode/
COPY --chown=${UID}:${GID} config/gitconfig /home/opencode/.gitconfig
COPY --chown=${UID}:${GID} .env.example /home/opencode/.env.example
COPY --chown=root:root config/bin/entrypoint.sh /usr/local/bin/entrypoint.sh

# Run commands make the image's user the host user (Podman:
# --userns=keep-id:uid=1000,gid=1000, Docker: --user $(id -u):$(id -g)), so
# files created by the agent keep host ownership. Whatever UID the container
# runs as must therefore be able to write everywhere the agent writes: the
# home directory (baked config, the state volume initialization source,
# caches) and the mise data directory are world-writable. The container is
# a single-user trust boundary, so this does not widen the real exposure.
# The home half of the chmod is kept below the heavy /opt/mise layer and is
# cheap to rebuild: it changes with every configuration edit.
RUN chmod -R a+rwX /home/opencode

USER ${UID}:${GID}
WORKDIR /home/opencode/projects

# The default command is the interactive TUI, so a plain
# `docker run -it ... image` opens a session with no OpenCode installation
# on the host. Run the server explicitly for the web UI and the HTTP API:
# `docker run ... image opencode serve --hostname 0.0.0.0 --port 4096`.
# Any other command works too, for example
# `docker run ... image opencode run "Explain this repository"`.
# 4096 is the server port (server mode); 19988 is the browse relay the browser
# extension connects to — publish it on the host loopback, see docs/browser.md.
EXPOSE 4096
EXPOSE 19988
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["opencode"]
