#!/usr/bin/env bash
# Installs (or updates) the Reviewer bot's files and sweep automation on the Orca POC server.
# Run from your laptop, in this repo, AFTER you created the bot named "Reviewer" in the Orca app.
#   ./grokbot/orca/reviewer/install.sh
# Needs gcloud signed in with IAP access to the VM. Nothing is read from or written to secrets.
set -euo pipefail
PROJECT="${PROJECT:-spaces-poc-513618}"
ZONE="${ZONE:-us-central1-a}"
VM="${VM:-orca-poc-vm}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

env_prefix=""
[[ -n "${REVIEW_SINCE:-}" ]] && env_prefix="env REVIEW_SINCE=$(printf '%q' "$REVIEW_SINCE") "

tar -C "$here" -cz SOUL.md skills bin claude remote-install.sh |
  gcloud compute ssh "$VM" --project "$PROJECT" --zone "$ZONE" --tunnel-through-iap --quiet \
    --command "d=\$(mktemp -d) && tar -xz -C \"\$d\" && sudo ${env_prefix}bash \"\$d/remote-install.sh\" \"\$d\"; rc=\$?; rm -rf \"\$d\"; exit \$rc"
