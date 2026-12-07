#!/usr/bin/env bash
# Lists the roles of each harness service account and enforces the T1 IAM rules:
#   - no harness service account holds a basic role (Owner, Editor, Viewer);
#   - only the proxy's service account holds secretmanager.secretAccessor,
#     project-wide or on any harness secret (the fixed harness-* secrets and every
#     per-developer anthropic-key-* secret);
#   - the task-VM service account holds no secretAccessor at all.
# Exits non-zero on any violation. Reads IAM policies only; never reads secret values.
#
# Usage: scripts/check-iam.sh [PROJECT_ID]
# Requires: gcloud (authenticated), jq.
# Inherited folder or organization bindings are not inspected.

set -euo pipefail

PROJECT_ID="${1:-${PROJECT_ID:-spaces-poc-513618}}"
PROXY_SA="${PROXY_SA:-harness-proxy@${PROJECT_ID}.iam.gserviceaccount.com}"
TASK_VM_SA="${TASK_VM_SA:-harness-task-vm@${PROJECT_ID}.iam.gserviceaccount.com}"
SECRETS=(
  harness-github-app-private-key
  harness-linear-api-key
)
BASIC_ROLES='["roles/owner","roles/editor","roles/viewer"]'
ACCESSOR_ROLE="roles/secretmanager.secretAccessor"

failures=0
fail() {
  echo "FAIL: $*"
  failures=$((failures + 1))
}

mapfile -t harness_sas < <(
  gcloud iam service-accounts list --project "$PROJECT_ID" \
    --filter='email ~ ^harness-' --format='value(email)' | sort
)

for required in "$PROXY_SA" "$TASK_VM_SA"; do
  if ! printf '%s\n' "${harness_sas[@]}" | grep -qx "$required"; then
    fail "service account $required not found"
  fi
done

mapfile -t anthropic_secrets < <(
  gcloud secrets list --project "$PROJECT_ID" \
    --filter='name ~ /secrets/anthropic-key-[^/]+$' --format='value(name.basename())' | sort
)
SECRETS+=("${anthropic_secrets[@]}")
echo "Per-developer Anthropic key secrets: ${#anthropic_secrets[@]}"

project_policy="$(gcloud projects get-iam-policy "$PROJECT_ID" --format=json)"

declare -A secret_policies
for secret in "${SECRETS[@]}"; do
  if ! secret_policies[$secret]="$(gcloud secrets get-iam-policy "$secret" --project "$PROJECT_ID" --format=json)"; then
    fail "could not read IAM policy for secret $secret"
    secret_policies[$secret]='{}'
  fi
done

roles_for() { # policy member
  jq -r --arg m "$2" '[.bindings[]? | select(.members | index($m)) | .role] | unique | .[]' <<<"$1"
}

echo "Project: $PROJECT_ID"
echo
for sa in "${harness_sas[@]}"; do
  member="serviceAccount:$sa"
  echo "== $sa"
  project_roles="$(roles_for "$project_policy" "$member")"
  echo "  project roles:"
  if [[ -n "$project_roles" ]]; then
    while read -r role; do echo "    $role"; done <<<"$project_roles"
  else
    echo "    (none)"
  fi
  for secret in "${SECRETS[@]}"; do
    secret_roles="$(roles_for "${secret_policies[$secret]}" "$member")"
    if [[ -n "$secret_roles" ]]; then
      while read -r role; do echo "    secret $secret: $role"; done <<<"$secret_roles"
    fi
  done

  basic="$(jq -r --arg m "$member" --argjson basic "$BASIC_ROLES" \
    '[.bindings[]? | select((.members | index($m)) and (.role as $r | $basic | index($r))) | .role] | unique | join(", ")' \
    <<<"$project_policy")"
  if [[ -n "$basic" ]]; then
    fail "$sa holds basic role(s): $basic"
  fi
  echo
done

accessors_in() { # policy
  jq -r --arg r "$ACCESSOR_ROLE" '.bindings[]? | select(.role == $r) | .members[]' <<<"$1"
}

echo "== secretAccessor holders"
mapfile -t project_accessors < <(accessors_in "$project_policy" | sort -u)
for m in "${project_accessors[@]}"; do
  echo "  project-wide: $m"
  [[ "$m" == "serviceAccount:$PROXY_SA" ]] || fail "$m holds $ACCESSOR_ROLE project-wide"
done
for secret in "${SECRETS[@]}"; do
  mapfile -t holders < <(accessors_in "${secret_policies[$secret]}" | sort -u)
  echo "  $secret: ${holders[*]:-(none)}"
  for m in "${holders[@]}"; do
    [[ "$m" == "serviceAccount:$PROXY_SA" ]] || fail "$m holds $ACCESSOR_ROLE on $secret"
  done
  if ! printf '%s\n' "${holders[@]}" "${project_accessors[@]}" | grep -qx "serviceAccount:$PROXY_SA"; then
    fail "proxy service account lacks $ACCESSOR_ROLE on $secret"
  fi
done

task_vm_access="$(
  {
    accessors_in "$project_policy"
    for secret in "${SECRETS[@]}"; do accessors_in "${secret_policies[$secret]}"; done
  } | grep -cx "serviceAccount:$TASK_VM_SA" || true
)"
if [[ "$task_vm_access" -eq 0 ]]; then
  echo "  task-VM service account: no $ACCESSOR_ROLE (ok)"
else
  fail "task-VM service account $TASK_VM_SA holds $ACCESSOR_ROLE"
fi

echo
if [[ "$failures" -gt 0 ]]; then
  echo "check-iam: $failures failure(s)"
  exit 1
fi
echo "check-iam: pass"
