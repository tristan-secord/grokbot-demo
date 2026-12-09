#!/usr/bin/env bash
# Reads the latest version of anthropic-key-<person> from Secret Manager and makes one
# test call to the Anthropic API with it (GET /v1/models, which spends nothing and
# needs no model choice). Never prints the key: it is held in a variable and handed to
# curl on stdin, not on a command line.
#
# Usage: scripts/check-workspace.sh PERSON [--as proxy|task-vm]
#   --as proxy     read the secret as harness-proxy@ (gcloud impersonation)
#   --as task-vm   read the secret as harness-task-vm@; expected to be denied
#   (no --as)      use the active gcloud credentials, e.g. on the proxy VM itself
# Env:   PROJECT_ID (default spaces-poc-513618), ANTHROPIC_API_URL (default https://api.anthropic.com)
# Requires: gcloud, curl (7.55+), jq. Impersonation needs
#   roles/iam.serviceAccountTokenCreator on the service account (see RUNBOOK.md).
# Exit codes: 0 test call succeeded; 1 test call failed; 2 bad usage;
#   3 the secret could not be read (the expected result with --as task-vm).

set -euo pipefail

PROJECT_ID="${PROJECT_ID:-spaces-poc-513618}"
API_URL="${ANTHROPIC_API_URL:-https://api.anthropic.com}"

usage() {
  echo "usage: $0 PERSON [--as proxy|task-vm]" >&2
  exit 2
}

[[ $# -eq 1 || $# -eq 3 ]] || usage
person="$1"
if [[ ! "$person" =~ ^[a-z0-9]([a-z0-9-]{0,48}[a-z0-9])?$ ]]; then
  echo "error: PERSON must be a slug of lowercase letters, digits and hyphens (as in anthropic_key_people)" >&2
  exit 2
fi
secret="anthropic-key-${person}"

impersonate=()
identity="active gcloud credentials"
if [[ $# -eq 3 ]]; then
  [[ "$2" == "--as" ]] || usage
  case "$3" in
    proxy) sa="harness-proxy@${PROJECT_ID}.iam.gserviceaccount.com" ;;
    task-vm) sa="harness-task-vm@${PROJECT_ID}.iam.gserviceaccount.com" ;;
    *) usage ;;
  esac
  impersonate=(--impersonate-service-account "$sa")
  identity="$sa"
fi

echo "Secret:   ${secret} (project ${PROJECT_ID})"
echo "Identity: ${identity}"

errfile="$(mktemp)"
body="$(mktemp)"
trap 'rm -f "$errfile" "$body"' EXIT

if ! key="$(gcloud secrets versions access latest --secret "$secret" \
  --project "$PROJECT_ID" "${impersonate[@]}" 2>"$errfile")"; then
  unset key
  reason="$(grep -oE 'PERMISSION_DENIED|NOT_FOUND|FAILED_PRECONDITION|Permission [^ ]+ denied' "$errfile" | head -1 || true)"
  echo "check-workspace: cannot read ${secret} as ${identity} (${reason:-see gcloud error below})"
  sed 's/^/  gcloud: /' "$errfile" | head -5
  exit 3
fi
if [[ -z "$key" ]]; then
  echo "check-workspace: FAIL (${secret} latest version is empty)"
  exit 1
fi

status="$(printf 'x-api-key: %s\nanthropic-version: 2023-06-01\n' "$key" |
  curl -sS --max-time 30 -o "$body" -w '%{http_code}' -H @- "${API_URL}/v1/models?limit=1" || true)"

# Defensive: if the response somehow echoes the key, print nothing from it.
if grep -qF -- "$key" "$body"; then
  : >"$body"
fi
unset key

echo "Test call: GET /v1/models -> HTTP ${status:-none}"
if [[ "$status" == "200" ]]; then
  echo "check-workspace: pass"
  exit 0
fi
error="$(jq -r '.error | "\(.type): \(.message)"' "$body" 2>/dev/null || true)"
echo "check-workspace: FAIL (${error:-no error body})"
exit 1
