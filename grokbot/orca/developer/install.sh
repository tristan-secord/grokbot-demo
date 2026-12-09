#!/usr/bin/env bash
# Installs (or updates) the Developer bot's files and the grokbot-demo project on the Orca POC
# server. Run from your laptop, in this repo, AFTER you created the bot named "Developer" in the
# Orca app.
#   ./grokbot/orca/developer/install.sh
# Needs gcloud signed in with IAP access to the VM. No secret is printed or copied.
set -euo pipefail
PROJECT="${PROJECT:-spaces-poc-513618}"
ZONE="${ZONE:-us-central1-a}"
VM="${VM:-orca-poc-vm}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

tar -C "$here" -cz SOUL.md skills bin claude remote-install.sh |
  gcloud compute ssh "$VM" --project "$PROJECT" --zone "$ZONE" --tunnel-through-iap --quiet \
    --command "d=\$(mktemp -d) && tar -xz -C \"\$d\" && sudo bash \"\$d/remote-install.sh\" \"\$d\"; rc=\$?; rm -rf \"\$d\"; exit \$rc"
