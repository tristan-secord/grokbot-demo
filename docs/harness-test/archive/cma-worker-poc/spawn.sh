#!/bin/bash
# Called by `ant beta:worker poll --on-work` once per claimed work item (JSON on stdin).
# Env key stays on the host; the sandbox gets only the per-session work secret + the repo token.
set -euo pipefail
ANTHROPIC_WORK_SECRET="$(jq -r '.secret // empty')"; export ANTHROPIC_WORK_SECRET
D=/srv/cma/sessions/$ANTHROPIC_SESSION_ID
if [ ! -d "$D/grokbot-demo" ]; then
  mkdir -p "$D"; cp -a /srv/cma/golden/grokbot-demo "$D/"   # golden clone on harness-test incl. node_modules
  (cd "$D/grokbot-demo" && git fetch -q origin harness-test && git checkout -q -B harness-test origin/harness-test) || true
  chown -R 1000:1000 "$D"
fi
echo "$(date -u +%FT%TZ) spawn session=$ANTHROPIC_SESSION_ID work=$ANTHROPIC_WORK_ID" >> /srv/cma/spawn.log
GH_TOKEN="$(cat /run/cma/gh_token)"; export GH_TOKEN
exec docker run --rm --name "cma-$ANTHROPIC_SESSION_ID-$RANDOM" \
  --label cma.session="$ANTHROPIC_SESSION_ID" \
  --cap-drop ALL --security-opt no-new-privileges --pids-limit 512 --memory 3g --cpus 1.5 \
  -e ANTHROPIC_SESSION_ID -e ANTHROPIC_WORK_ID -e ANTHROPIC_ENVIRONMENT_ID -e ANTHROPIC_WORK_SECRET -e GH_TOKEN \
  -v "$D":/workspace cma-sandbox:poc
