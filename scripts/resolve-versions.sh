#!/usr/bin/env bash
#
# Resolve the current upstream versions used by the image build.
#
# Prints KEY=VALUE lines to stdout:
#   opencode=<semver>  latest stable release of the upstream OpenCode image
#   node=<semver>      newest Node LTS the arm64 musl mirror provides
#   browse=<semver>    latest stable release of the browse MCP server
#
# Used by the GitHub Actions workflow. The update-pins job compares the
# result against versions.json in the repository and opens a pull request
# when they differ.

set -euo pipefail

UPSTREAM_REPO="anomalyco/opencode"

# Community mirror that builds musl binaries for non-x86_64 architectures.
# It publishes a new Node release days after nodejs.org does, so the URL is
# overridable for tests.
UNOFFICIAL_MIRROR="${UNOFFICIAL_MIRROR:-https://unofficial-builds.nodejs.org/download/release}"

# The npm registry that publishes the browse MCP server (@opencode/browse).
# Overridable for tests.
NPM_REGISTRY="${NPM_REGISTRY:-https://registry.npmjs.org}"

# How many newest LTS releases to consider while looking for one the mirror
# has already built.
LTS_CANDIDATES=5

# Fetch the newest stable tag of the upstream image. The GHCR tag list is
# paginated, so follow the Link header until the last page. Prereleases and
# moving tags (latest, snapshot-*) are filtered out.
latest_opencode() {
  local repo="${UPSTREAM_REPO}" token hdr url last body tags=""
  token="$(curl -fsS \
    "https://ghcr.io/token?scope=repository:${repo}:pull&service=ghcr.io" |
    jq -r .token)"
  hdr="$(mktemp)"
  url="https://ghcr.io/v2/${repo}/tags/list?n=1000"
  while :; do
    body="$(curl -fsS -D "$hdr" -H "Authorization: Bearer ${token}" "$url")"
    tags+="$(jq -r '.tags[]?' <<<"$body")"$'\n'
    last="$(sed -nE 's/.*[?&]last=([^&>]*).*/\1/p' "$hdr" |
      awk 'NR == 1 { print; exit }')"
    [[ -n "$last" ]] || break
    url="https://ghcr.io/v2/${repo}/tags/list?n=1000&last=${last}"
  done
  rm -f "$hdr"
  printf '%s\n' "$tags" |
    grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1 || true
}

# The newest stable release of the browse MCP server. The registry's `latest`
# dist-tag never points at the `-dev.N` prereleases, so reading it is enough;
# the Containerfile installs exactly this version from npm.
latest_browse() {
  curl -fsS "${NPM_REGISTRY}/@opencode/browse" |
    jq -r '.["dist-tags"].latest // empty'
}

# Print "available", "missing" or "error" for the linux-arm64-musl build of
# a Node version on the unofficial-builds mirror.
probe_arm64_musl() {
  local url="$1" code
  code="$(curl -s -o /dev/null -I --max-time 20 -w '%{http_code}' "$url" || true)"
  case "$code" in
  200 | 206) echo available && return ;;
  404 | 451) echo missing && return ;;
  esac
  # Some static hosts reject HEAD; confirm with a ranged GET before calling
  # it an error.
  code="$(curl -s -o /dev/null -r 0-0 --max-time 20 -w '%{http_code}' "$url" || true)"
  case "$code" in
  200 | 206) echo available ;;
  404 | 451) echo missing ;;
  *) echo error ;;
  esac
}

# The newest LTS releases from nodejs.org, newest first. index.json carries
# the "v" prefix (v26.13.1); strip it for mise and tags.
lts_candidates() {
  curl -fsSL https://nodejs.org/dist/index.json |
    jq -r --argjson n "$LTS_CANDIDATES" \
      '[.[] | select(.lts != null and .lts != false)][0:$n][] | .version | sub("^v"; "")'
}

# The Containerfile installs Node for arm64 from the unofficial-builds
# mirror, so a version the mirror has not built yet would break the arm64
# half of every multi-arch build. Walk the newest LTS releases from newest
# to oldest and print the first one the mirror already provides.
resolve_node() {
  local newest="" picked="" candidate url result attempt
  while IFS= read -r candidate; do
    newest="${newest:-$candidate}"
    url="${UNOFFICIAL_MIRROR}/v${candidate}/node-v${candidate}-linux-arm64-musl.tar.gz"
    result="error"
    for attempt in 1 2 3; do
      result="$(probe_arm64_musl "$url")"
      if [[ "$result" != "error" ]]; then
        break
      fi
      if ((attempt < 3)); then
        sleep 3
      fi
    done
    case "$result" in
    available)
      picked="$candidate"
      break
      ;;
    missing) ;;
    error)
      echo "Could not reach ${UNOFFICIAL_MIRROR} to verify Node ${candidate}." >&2
      exit 1
      ;;
    esac
  done < <(lts_candidates)
  if [[ -z "$picked" ]]; then
    echo "No recent Node LTS has a linux-arm64-musl build on ${UNOFFICIAL_MIRROR}." >&2
    exit 1
  fi
  if [[ "$picked" != "$newest" ]]; then
    echo "Node ${newest} is not on the arm64 musl mirror yet; using ${picked}." >&2
  fi
  echo "$picked"
}

OC="$(latest_opencode)"
NODE="$(resolve_node)"
BROWSE="$(latest_browse)"

if [[ ! "$OC" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Could not resolve the latest OpenCode version." >&2
  exit 1
fi
if [[ ! "$NODE" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Could not resolve the current Node LTS version." >&2
  exit 1
fi
if [[ ! "$BROWSE" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Could not resolve the latest @opencode/browse version." >&2
  exit 1
fi

echo "opencode=${OC}"
echo "node=${NODE}"
echo "browse=${BROWSE}"
