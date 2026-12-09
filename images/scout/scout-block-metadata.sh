#!/usr/bin/env bash
# Keeps the bot process user (orca) away from the GCE metadata server, which
# hands out the VM service account's OAuth tokens (and with them the
# scout-anthropic-api-key secret) and the instance metadata. Google Cloud
# firewalls never filter 169.254.169.254, so this is done on the VM with
# nftables, matching the socket owner (meta skuid).
#
# The orca user may still use the metadata server as its DNS resolver (port 53);
# everything else to it (HTTP on port 80, tokens, attributes) is rejected.
# root (startup script, scout-load-secrets, the guest agent) is unaffected.
#
# Run by orca.service as ExecStartPre (with root privileges) before every start,
# so the service never runs without the rule; it fails, and the service does not
# start, if nftables is missing or the rule cannot be loaded. Idempotent.
set -euo pipefail
# orca.service's EnvironmentFile sets the orca user's PATH, which has no
# /usr/sbin, and systemd passes it to this "+" ExecStartPre too. Debian 12's
# nftables package installs only /usr/sbin/nft, so use that path and a root PATH.
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
NFT=/usr/sbin/nft

log() { echo "scout-block-metadata: $*" >&2; }

if [[ ! -x "$NFT" ]]; then
  log "FATAL: $NFT not found (package nftables); refusing to start orca without the metadata block"
  exit 1
fi
if ! id -u orca >/dev/null 2>&1; then
  log "FATAL: user orca does not exist"
  exit 1
fi

# One atomic transaction: create (so delete cannot fail), delete, recreate.
"$NFT" -f - <<'NFT'
table inet scout_metadata
delete table inet scout_metadata
table inet scout_metadata {
  chain output {
    type filter hook output priority filter; policy accept;
    meta skuid "orca" ip daddr 169.254.169.254 udp dport 53 accept
    meta skuid "orca" ip daddr 169.254.169.254 tcp dport 53 accept
    meta skuid "orca" ip daddr 169.254.169.254 counter reject
    meta skuid "orca" ip6 daddr fd20:ce::254 counter reject
  }
}
NFT

if ! "$NFT" list chain inet scout_metadata output | grep -q 'ip daddr 169.254.169.254 counter'; then
  log "FATAL: metadata block rule not present after loading"
  exit 1
fi
log "metadata server blocked for user orca (DNS allowed)"
