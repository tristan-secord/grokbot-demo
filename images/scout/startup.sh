#!/usr/bin/env bash
# Scout VM startup script. Runs as root on every boot (GCE startup-script).
# Installs nftables, pinned Node.js, Claude Code and the Orca headless server,
# then installs and (re)starts the orca systemd service, which blocks the
# metadata server for the orca user before it starts. Idempotent: a component
# already at its pinned version is left alone. Adapted from
# images/orca-poc/startup.sh; Scout has no gh and no GitHub, Linear, Drive or
# Slack credentials.
#
# Configuration comes from instance metadata attributes set by
# infra/scout/compute.tf. This script never reads or prints a secret value;
# secrets are loaded by /usr/local/bin/scout-load-secrets (ExecStartPre).
set -euo pipefail
umask 022
# Root PATH with the sbin directories (useradd, ldconfig, runuser, nft), whatever
# the metadata script runner passes in.
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH

log() { echo "scout-startup: $*"; }
fatal() {
  echo "scout-startup: FATAL: $*" >&2
  exit 1
}

MD_URL="http://metadata.google.internal/computeMetadata/v1/instance/attributes"
md() { curl -fsS -H "Metadata-Flavor: Google" "${MD_URL}/$1"; }

# Downloads $1 to $2 and checks it against sha256 $3. Exits on mismatch.
fetch_verified() {
  local url=$1 dest=$2 want=$3 got
  curl -fsSL --retry 10 --retry-delay 5 --retry-connrefused -o "$dest" "$url"
  got=$(sha256sum "$dest" | cut -d' ' -f1)
  if [[ "$got" != "$want" ]]; then
    log "FATAL: sha256 mismatch for $url (expected $want, got $got)"
    rm -f "$dest"
    exit 1
  fi
}

ORCA_VERSION=$(md scout-orca-version)
ORCA_SHA256=$(md scout-orca-sha256)
ORCA_PORT=$(md scout-orca-port)
NODE_VERSION=$(md scout-node-version)
NODE_SHA256=$(md scout-node-sha256)
CLAUDE_CODE_VERSION=$(md scout-claude-code-version)

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# --- service user and directories -------------------------------------------
# /var/lib/orca is root-owned so root-written files there (pairing.json) cannot
# be swapped for a symlink by the orca user.
if ! id orca >/dev/null 2>&1; then
  useradd --system --user-group --home-dir /var/lib/orca/home --no-create-home \
    --shell /bin/bash orca
fi
install -d -m 0755 -o root -g root /var/lib/orca /etc/orca
install -d -m 0700 -o orca -g orca /var/lib/orca/home /var/lib/orca/profile
install -d -m 0755 -o orca -g orca /var/lib/orca/workspace
# Root's gcloud state lives here (scout-load-secrets sets CLOUDSDK_CONFIG),
# never in the orca user's HOME.
install -d -m 0700 -o root -g root /var/lib/orca-secrets /var/lib/orca-secrets/gcloud

# Orca managed policy (read by orcad at startup; root:root 0644, no symlink).
# disableUpdates: the server reports remoteUpdateSupport.reason
# "disabled-by-host-policy". disableTelemetry: documented managed-policy key.
printf '%s\n' '{"disableUpdates": true, "disableTelemetry": true}' >"$WORK/managed-policy.json"
install -m 0644 -o root -g root "$WORK/managed-policy.json" /etc/orca/managed-policy.json

# --- OS packages: git (Orca works on git repositories and worktrees),
# libatomic1 (the official Node.js linux-x64 build links against it; the
# Debian 12 GCE image doesn't ship it) and nftables (scout-block-metadata) ---
if ! command -v git >/dev/null 2>&1 || ! ldconfig -p | grep 'libatomic\.so\.1' >/dev/null ||
  [[ ! -x /usr/sbin/nft ]]; then
  log "installing git, libatomic1 and nftables from the Debian archive"
  DEBIAN_FRONTEND=noninteractive apt-get update -q
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends git libatomic1 nftables
fi
# scout-block-metadata (orca.service's first ExecStartPre) runs /usr/sbin/nft
# and refuses to start Orca without it; say so here, before the service exists.
[[ -x /usr/sbin/nft ]] || fatal "/usr/sbin/nft missing after installing nftables; orca.service would never start"
ldconfig -p | grep 'libatomic\.so\.1' >/dev/null || fatal "libatomic.so.1 missing after installing libatomic1"
# Everything else this script and the helpers run; on Debian 12 GCE images
# these come with the image (coreutils, tar, gzip, curl, passwd, util-linux,
# systemd); git is installed above.
for cmd in curl sha256sum tar gzip install useradd runuser systemctl git; do
  command -v "$cmd" >/dev/null 2>&1 || fatal "required command $cmd not found"
done
# scout-load-secrets starts Orca without the key if gcloud is missing; warn here.
command -v gcloud >/dev/null 2>&1 || log "WARNING: gcloud not found; scout-load-secrets cannot read scout-anthropic-api-key"

# --- Node.js (pinned, from nodejs.org) ---------------------------------------
NODE_DIR="/usr/local/lib/nodejs/node-v${NODE_VERSION}-linux-x64"
if [[ ! -x "$NODE_DIR/bin/node" ]]; then
  log "installing Node.js v${NODE_VERSION}"
  fetch_verified "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.gz" \
    "$WORK/node.tar.gz" "$NODE_SHA256"
  install -d -m 0755 /usr/local/lib/nodejs
  tar -xzf "$WORK/node.tar.gz" -C /usr/local/lib/nodejs
fi
for bin in node npm npx; do
  ln -sfn "$NODE_DIR/bin/$bin" "/usr/local/bin/$bin"
done

# --- Claude Code (pinned, from registry.npmjs.org) ---------------------------
if [[ "$(/usr/local/bin/claude --version 2>/dev/null || true)" != "${CLAUDE_CODE_VERSION}"* ]]; then
  log "installing @anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}"
  PATH="$NODE_DIR/bin:$PATH" npm install --global --no-fund --no-audit \
    --prefix /usr/local "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}"
fi

# --- Orca headless server (pinned release tarball) ---------------------------
if [[ "$(head -n1 /opt/orca/VERSION 2>/dev/null || true)" != "orca ${ORCA_VERSION}" ]]; then
  log "installing Orca server v${ORCA_VERSION}"
  fetch_verified "https://github.com/stablyai/orca/releases/download/v${ORCA_VERSION}/orca-server-linux-x64.tar.gz" \
    "$WORK/orca.tar.gz" "$ORCA_SHA256"
  rm -rf /opt/orca.new
  install -d -m 0755 -o root -g root /opt/orca.new
  tar -xzf "$WORK/orca.tar.gz" -C /opt/orca.new --strip-components=1 --no-same-owner
  systemctl stop orca.service 2>/dev/null || true
  rm -rf /opt/orca.old
  if [[ -d /opt/orca ]]; then mv /opt/orca /opt/orca.old; fi
  mv /opt/orca.new /opt/orca
  rm -rf /opt/orca.old
fi

# --- helpers, environment and service ----------------------------------------
md scout-block-metadata-script >"$WORK/block-metadata"
install -m 0755 -o root -g root "$WORK/block-metadata" /usr/local/bin/scout-block-metadata
md scout-load-secrets-script >"$WORK/load-secrets"
install -m 0755 -o root -g root "$WORK/load-secrets" /usr/local/bin/scout-load-secrets
md scout-pair-script >"$WORK/pair"
install -m 0755 -o root -g root "$WORK/pair" /usr/local/bin/scout-pair
md scout-secret-ids >"$WORK/secret-ids"
install -m 0644 -o root -g root "$WORK/secret-ids" /etc/orca/secret-ids
md scout-systemd-unit >"$WORK/orca.service"
install -m 0644 -o root -g root "$WORK/orca.service" /etc/systemd/system/orca.service

# Non-secret service environment. Secrets live in /etc/orca/secrets.env (0600).
cat >"$WORK/orca.env" <<EOF
ORCA_USER_DATA_PATH=/var/lib/orca/profile
ORCA_PROJECT_ROOT=/var/lib/orca/workspace
ORCA_PORT=${ORCA_PORT}
ORCA_BACKGROUND_LAUNCH=1
ORCA_TELEMETRY_DISABLED=1
DO_NOT_TRACK=1
DISABLE_AUTOUPDATER=1
CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
HOME=/var/lib/orca/home
PATH=/opt/orca/bin:/usr/local/bin:/usr/bin:/bin
EOF
install -m 0644 -o root -g root "$WORK/orca.env" /etc/orca/orca.env

systemctl daemon-reload
systemctl enable orca.service
systemctl restart orca.service
log "done: Orca ${ORCA_VERSION} on 0.0.0.0:${ORCA_PORT}"
