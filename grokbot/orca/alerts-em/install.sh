#!/usr/bin/env bash
# Installs (or updates) the Alerts EM bot's files and its (disabled) schedule on the Orca POC
# server. The Developer bot (grokbot/orca/developer) should exist too: the EM hands tickets to it.
# Run from your laptop, in this repo, AFTER you created the bot named "Alerts EM" in the Orca app.
#   ./grokbot/orca/alerts-em/install.sh
# Needs gcloud signed in with IAP access to the VM. No secret is printed or copied.
set -euo pipefail
PROJECT="${PROJECT:-spaces-poc-513618}"
ZONE="${ZONE:-us-central1-a}"
VM="${VM:-orca-poc-vm}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

env_prefix=""
for v in ALERTS_TEAM ALERTS_PROJECTS ALERTS_LABELS READY_STATES MAX_IN_FLIGHT ALERTS_SCHEDULE; do
  [[ -n "${!v:-}" ]] && env_prefix+="$v=$(printf '%q' "${!v}") "
done
[[ -n "$env_prefix" ]] && env_prefix="env $env_prefix"

tar -C "$here" -cz SOUL.md skills bin claude remote-install.sh |
  gcloud compute ssh "$VM" --project "$PROJECT" --zone "$ZONE" --tunnel-through-iap --quiet \
    --command "d=\$(mktemp -d) && tar -xz -C \"\$d\" && sudo ${env_prefix}bash \"\$d/remote-install.sh\" \"\$d\"; rc=\$?; rm -rf \"\$d\"; exit \$rc"
