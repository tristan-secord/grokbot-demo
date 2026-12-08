#!/usr/bin/env bash
# Asks the running Orca server for a pairing offer (orca-ide pair) and writes it
# to /var/lib/orca/pairing.json (root:root 0600) and stdout. The service runs
# with --no-pairing so no pairing link ever reaches the journal.
# Usage: sudo orca-poc-pair [--rotate]
set -euo pipefail
umask 077

if [[ $EUID -ne 0 ]]; then
  echo "run as root: sudo orca-poc-pair" >&2
  exit 1
fi

OUT=/var/lib/orca/pairing.json
tmp=$(mktemp /var/lib/orca/.pairing.XXXXXX)
trap 'rm -f "$tmp"' EXIT

# 127.0.0.1 is the address the laptop dials through its SSH/IAP port forward.
runuser -u orca -- env HOME=/var/lib/orca/home ORCA_USER_DATA_PATH=/var/lib/orca/profile \
  ORCA_TELEMETRY_DISABLED=1 DO_NOT_TRACK=1 \
  /opt/orca/bin/orca-ide pair --address 127.0.0.1 --json "$@" >"$tmp"

mv -f "$tmp" "$OUT"
trap - EXIT
cat "$OUT"
