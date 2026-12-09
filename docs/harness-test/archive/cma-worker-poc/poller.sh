#!/bin/bash
# Runs as root via systemd. Fetches secrets from Secret Manager (never written to the sandbox image).
set -euo pipefail
mkdir -p /run/cma && chmod 700 /run/cma
gcloud secrets versions access latest --secret=harness-gh-token > /run/cma/gh_token; chmod 600 /run/cma/gh_token
ANTHROPIC_ENVIRONMENT_KEY="$(gcloud secrets versions access latest --secret=cma-harness-env-key)"; export ANTHROPIC_ENVIRONMENT_KEY
export ANTHROPIC_ENVIRONMENT_ID="$(cat /etc/cma/environment_id)"
exec ant beta:worker poll --on-work /opt/cma/spawn.sh --log-format json
