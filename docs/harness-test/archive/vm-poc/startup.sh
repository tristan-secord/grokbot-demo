#!/bin/bash
# Idempotent boot script for the harness-test VM.
set -u
md() { curl -fs -H 'Metadata-Flavor: Google' "http://metadata.google.internal/computeMetadata/v1/instance/attributes/$1"; }
if ! command -v node >/dev/null || [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 20 ]; then
  apt-get update -qq && apt-get install -y -qq curl git ca-certificates jq python3 >/dev/null
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash - >/dev/null 2>&1
  apt-get install -y -qq nodejs >/dev/null
fi
id agent >/dev/null 2>&1 || useradd -m -s /bin/bash agent
command -v claude >/dev/null || npm install -g @anthropic-ai/claude-code >/var/log/claude-install.log 2>&1
install -d -m 0750 -o root -g agent /etc/harness
umask 027
{ echo "ANTHROPIC_API_KEY=$(md anthropic-api-key)"; echo "GH_TOKEN=$(md gh-token)"; } > /etc/harness/env
chown root:agent /etc/harness/env; chmod 0640 /etc/harness/env
# Subscription mode: Claude Pro OAuth token, no API key.
{ echo "CLAUDE_CODE_OAUTH_TOKEN=$(md claude-oauth-token)"; echo "GH_TOKEN=$(md gh-token)"; } > /etc/harness/env.subscription
chown root:agent /etc/harness/env.subscription; chmod 0640 /etc/harness/env.subscription
touch /var/log/harness-startup-done
