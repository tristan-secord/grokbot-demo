#!/usr/bin/env bash
# Startup script of the image builder VM (set by scripts/build-image.sh).
# Unpacks the image source from the "harness-image-src" metadata attribute (a
# base64 tar.gz of provision.sh, startup.sh, versions.env and files/ from
# images/harness-task), runs provision.sh, and reports the result in guest
# attribute harness-build/status: "done" or "failed". build-image.sh polls
# that attribute, so no SSH is needed. Output goes to the serial console.

set -euo pipefail

MD="http://metadata.google.internal/computeMetadata/v1/instance"
SRC=/var/tmp/harness-image

report() {
  curl -fsS -X PUT -H "Metadata-Flavor: Google" --data "$1" \
    "$MD/guest-attributes/harness-build/status" || echo "harness-build: could not set guest attribute" >&2
}

on_exit() {
  local rc=$?
  if [[ $rc -eq 0 ]]; then
    echo "harness-build: done"
    report "done"
  else
    echo "harness-build: failed (exit $rc)"
    report "failed"
  fi
}
trap on_exit EXIT

echo "harness-build: start"
rm -rf "$SRC"
mkdir -p "$SRC"
curl -fsS -H "Metadata-Flavor: Google" "$MD/attributes/harness-image-src" | base64 -d | tar -xz -C "$SRC"
bash "$SRC/provision.sh" "$SRC"
rm -rf "$SRC"
sync
