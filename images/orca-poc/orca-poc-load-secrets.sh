#!/usr/bin/env bash
# Reads the latest version of each orca-poc secret from Secret Manager and
# writes /etc/orca/secrets.env (root:root 0600) for the orca service.
# Run by orca.service as ExecStartPre (with root privileges) and safe to run by
# hand. A secret with no enabled version is skipped with a log line, so Orca
# still starts. Values are never printed.
#
# /etc/orca/secret-ids lines: ENV_VAR[,ENV_VAR...]=secret-id
set -euo pipefail
umask 077

log() { echo "orca-poc-load-secrets: $*" >&2; }

IDS_FILE=/etc/orca/secret-ids
OUT=/etc/orca/secrets.env
PROJECT=$(curl -fsS -H "Metadata-Flavor: Google" \
  http://metadata.google.internal/computeMetadata/v1/project/project-id)

if ! command -v gcloud >/dev/null 2>&1; then
  log "gcloud not found; writing an empty $OUT"
  : >"$OUT"
  exit 0
fi

tmp=$(mktemp /etc/orca/.secrets.env.XXXXXX)
trap 'rm -f "$tmp"' EXIT

while IFS='=' read -r vars secret_id; do
  [[ -z "$vars" || "$vars" == \#* ]] && continue
  if ! value=$(gcloud secrets versions access latest --secret="$secret_id" \
    --project="$PROJECT" --quiet 2>/dev/null); then
    log "secret $secret_id is not populated yet (no enabled version) or not readable; starting without $vars"
    continue
  fi
  # Tokens are single-line; refuse anything systemd's EnvironmentFile parser
  # could misread instead of trying to quote it.
  if [[ -z "$value" || ! "$value" =~ ^[A-Za-z0-9._:/+=-]+$ ]]; then
    log "secret $secret_id is empty or has unexpected characters; skipping $vars"
    continue
  fi
  IFS=',' read -ra names <<<"$vars"
  for name in "${names[@]}"; do
    printf '%s=%s\n' "$name" "$value" >>"$tmp"
  done
  log "loaded $secret_id into $vars"
done <"$IDS_FILE"

chown root:root "$tmp"
chmod 0600 "$tmp"
mv -f "$tmp" "$OUT"
trap - EXIT
