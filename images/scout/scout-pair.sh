#!/usr/bin/env bash
# Asks the running Orca server for a pairing offer (orca-ide pair) addressed to
# Scout's internal load balancer, and writes it to /var/lib/orca/pairing.json
# (root:root 0600) and stdout. The service runs with --no-pairing so no pairing
# link ever reaches the journal.
# Usage: sudo scout-pair [--rotate]
set -euo pipefail
umask 077
# runuser is in /usr/sbin; do not depend on the caller's PATH.
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH

if [[ $EUID -ne 0 ]]; then
  echo "run as root: sudo scout-pair" >&2
  exit 1
fi

# The address dev and Org VMs dial (instance metadata, set by infra/scout).
ADDRESS=$(curl -fsS -H "Metadata-Flavor: Google" \
  http://metadata.google.internal/computeMetadata/v1/instance/attributes/scout-ilb-address)

OUT=/var/lib/orca/pairing.json
tmp=$(mktemp /var/lib/orca/.pairing.XXXXXX)
trap 'rm -f "$tmp"' EXIT

runuser -u orca -- env HOME=/var/lib/orca/home ORCA_USER_DATA_PATH=/var/lib/orca/profile \
  ORCA_TELEMETRY_DISABLED=1 DO_NOT_TRACK=1 \
  /opt/orca/bin/orca-ide pair --address "$ADDRESS" --json "$@" >"$tmp"

mv -f "$tmp" "$OUT"
trap - EXIT
cat "$OUT"
