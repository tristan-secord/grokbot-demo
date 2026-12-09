#!/usr/bin/env bash
# Provisions the harness task image. Runs once, as root, on the builder VM (from
# startup.sh); never on a task VM.
#
# Usage: provision.sh SRC_DIR   (SRC_DIR = the unpacked image source from images/harness-task)

set -euo pipefail

SRC="$1"
# shellcheck source=SCRIPTDIR/versions.env
# shellcheck source=versions.env
source "$SRC/versions.env"
export DEBIAN_FRONTEND=noninteractive HOME=/root
APT_OPTS=(-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)

step() { echo "harness-build: $*"; }

step "apt-get update && upgrade (once, at build time)"
apt-get update
apt-get "${APT_OPTS[@]}" upgrade
apt-get "${APT_OPTS[@]}" install ca-certificates curl xz-utils git

# No automatic or scheduled patching: packages change only by rebuilding the image.
step "remove unattended-upgrades, disable apt timers"
apt-get "${APT_OPTS[@]}" purge unattended-upgrades
systemctl disable --now apt-daily.timer apt-daily-upgrade.timer
systemctl mask apt-daily.service apt-daily-upgrade.service apt-daily.timer apt-daily-upgrade.timer
install -o root -g root -m 0644 "$SRC/files/etc/apt/apt.conf.d/99harness-no-auto-upgrades" \
  /etc/apt/apt.conf.d/99harness-no-auto-upgrades

step "Node.js $NODE_VERSION"
node_tar="node-v${NODE_VERSION}-linux-x64.tar.xz"
node_dir="/opt/node-v${NODE_VERSION}"
curl -fsSL -o "/tmp/$node_tar" "https://nodejs.org/dist/v${NODE_VERSION}/$node_tar"
echo "$NODE_SHA256  /tmp/$node_tar" | sha256sum -c -
mkdir -p "$node_dir"
tar -xJf "/tmp/$node_tar" -C "$node_dir" --strip-components=1 --no-same-owner
rm -f "/tmp/$node_tar"
for bin in node npm npx; do
  ln -sfn "$node_dir/bin/$bin" "/usr/local/bin/$bin"
done
node --version

step "Claude Code $CLAUDE_CODE_VERSION"
npm install --global --prefix /usr/local --no-fund --no-audit "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}"
installed="$(claude --version | awk '{ print $1 }')"
[[ "$installed" == "$CLAUDE_CODE_VERSION" ]] || {
  echo "claude --version reports $installed, want $CLAUDE_CODE_VERSION" >&2
  exit 1
}

step "managed settings"
install -d -o root -g root -m 0755 /etc/claude-code
install -o root -g root -m 0644 "$SRC/files/etc/claude-code/managed-settings.json" \
  /etc/claude-code/managed-settings.json

step "agent user, /opt/harness/bin, kill_all"
id agent >/dev/null 2>&1 || useradd --create-home --shell /bin/bash agent
install -d -o root -g root -m 0755 /opt/harness /opt/harness/bin
install -o root -g root -m 0755 "$SRC/files/opt/harness/bin/kill_all" /opt/harness/bin/kill_all

step "clean up"
apt-get clean
rm -rf /var/lib/apt/lists/* /root/.npm /root/.cache /tmp/* /var/tmp/*.tmp
# Each VM booted from the image gets its own machine id.
truncate -s 0 /etc/machine-id
rm -f /var/lib/dbus/machine-id
step "provisioned"
