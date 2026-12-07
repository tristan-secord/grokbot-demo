#!/usr/bin/env bash
# Pulls the remote Terraform state and fails if it could hold a secret value:
# any google_secret_manager_secret_version resource, or any secret_data or payload
# attribute. Prints resource addresses only, never attribute values.
#
# Usage: scripts/check-state.sh   (run after `terraform init -backend-config=backend.hcl`)
# Requires: terraform, jq.

set -euo pipefail

cd "$(dirname "$0")/.."

state="$(terraform state pull)"

echo "Resources in state:"
jq -r '.resources[]? | "  \(.mode).\(.type).\(.name)"' <<<"$state" | sort -u

versions="$(jq -r '[.resources[]? | select(.type == "google_secret_manager_secret_version")] | length' <<<"$state")"
secret_attrs="$(jq -r '[.. | objects | to_entries[] | select(.key == "secret_data" or .key == "payload")] | length' <<<"$state")"

echo
if [[ "$versions" -ne 0 || "$secret_attrs" -ne 0 ]]; then
  echo "check-state: FAIL ($versions secret version resource(s), $secret_attrs secret value attribute(s))"
  exit 1
fi
echo "check-state: pass (no secret versions or secret value attributes in state)"
