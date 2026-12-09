#!/usr/bin/env bash
# Lists the roles of each harness service account and enforces the T1 IAM rules:
#   - no harness service account holds a basic role (Owner, Editor, Viewer);
#   - only the proxy's service account holds secretmanager.secretAccessor,
#     project-wide or on any harness secret (the fixed harness-* secrets and every
#     per-developer anthropic-key-* secret);
#   - the task-VM service account holds no secretAccessor at all;
#   - the anthropic-key-* secrets match developers.auto.tfvars one to one, and each
#     holds exactly two bindings: secretAccessor for the proxy and secretVersionAdder
#     for its own developer;
#   - a listed developer holds nothing on any other harness secret and no
#     roles/secretmanager.* role project-wide.
# Exits non-zero on any violation. Reads IAM policies only; never reads secret values.
#
# Usage: scripts/check-iam.sh [PROJECT_ID]
# Env:   DEVELOPERS_FILE (default: developers.auto.tfvars next to this folder)
# Requires: gcloud (authenticated), jq.
# Inherited folder or organization bindings are not inspected.

set -euo pipefail
export LC_ALL=C

PROJECT_ID="${1:-${PROJECT_ID:-spaces-poc-513618}}"
PROXY_SA="${PROXY_SA:-harness-proxy@${PROJECT_ID}.iam.gserviceaccount.com}"
TASK_VM_SA="${TASK_VM_SA:-harness-task-vm@${PROJECT_ID}.iam.gserviceaccount.com}"
SECRETS=(
  harness-github-app-private-key
  harness-linear-api-key
)
BASIC_ROLES='["roles/owner","roles/editor","roles/viewer"]'
ACCESSOR_ROLE="roles/secretmanager.secretAccessor"
ADDER_ROLE="roles/secretmanager.secretVersionAdder"
DEVELOPERS_FILE="${DEVELOPERS_FILE:-$(dirname "$0")/../developers.auto.tfvars}"

failures=0
fail() {
  echo "FAIL: $*"
  failures=$((failures + 1))
}

# slug = "user:..." lines inside anthropic_key_people; comment lines are skipped.
declare -A developer_member
if [[ -r "$DEVELOPERS_FILE" ]]; then
  while IFS=$'\t' read -r slug member; do
    developer_member[$slug]="$member"
  done < <(sed -E 's/#.*$//' "$DEVELOPERS_FILE" |
    sed -nE 's/^[[:space:]]*"?([a-z0-9-]+)"?[[:space:]]*=[[:space:]]*"([^"]*)".*$/\1\t\2/p')
else
  fail "cannot read $DEVELOPERS_FILE"
fi
for slug in "${!developer_member[@]}"; do
  [[ "${developer_member[$slug]}" =~ ^user:[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]] ||
    fail "developer $slug has no Google account in $DEVELOPERS_FILE (placeholder?)"
done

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

lc() { tr '[:upper:]' '[:lower:]'; }
bindings_in() { # policy -> "role member" lines, members lowercased
  jq -r '.bindings[]? | .role as $r | .members[] | "\($r) \(. | ascii_downcase)"' <<<"$1" | sort -u
}

echo
echo "== Per-developer Anthropic key secrets (from $(basename "$DEVELOPERS_FILE"): ${#developer_member[@]} developer(s))"
for slug in "${!developer_member[@]}"; do
  printf '%s\n' "${anthropic_secrets[@]}" | grep -qx "anthropic-key-$slug" ||
    fail "developer $slug is listed but anthropic-key-$slug does not exist (not applied?)"
done
for secret in "${anthropic_secrets[@]}"; do
  slug="${secret#anthropic-key-}"
  echo "  $secret:"
  bindings_in "${secret_policies[$secret]}" | sed 's/^/    /'
  if [[ -z "${developer_member[$slug]:-}" ]]; then
    fail "$secret exists but $slug is not in $(basename "$DEVELOPERS_FILE")"
    continue
  fi
  expected="$(printf '%s %s\n%s %s\n' \
    "$ACCESSOR_ROLE" "$(lc <<<"serviceAccount:$PROXY_SA")" \
    "$ADDER_ROLE" "$(lc <<<"${developer_member[$slug]}")" | sort -u)"
  actual="$(bindings_in "${secret_policies[$secret]}")"
  while read -r line; do
    [[ -n "$line" ]] && fail "$secret is missing binding: $line"
  done < <(comm -23 <(echo "$expected") <(echo "$actual"))
  while read -r line; do
    [[ -n "$line" ]] && fail "$secret has an unexpected binding: $line"
  done < <(comm -13 <(echo "$expected") <(echo "$actual"))
done

for slug in "${!developer_member[@]}"; do
  member="$(lc <<<"${developer_member[$slug]}")"
  for secret in "${SECRETS[@]}"; do
    [[ "$secret" == "anthropic-key-$slug" ]] && continue
    while read -r role; do
      [[ -n "$role" ]] && fail "developer $slug ($member) holds $role on $secret"
    done < <(bindings_in "${secret_policies[$secret]}" | awk -v m="$member" '$2 == m { print $1 }')
  done
  while read -r role; do
    [[ -n "$role" ]] && fail "developer $slug ($member) holds $role project-wide"
  done < <(bindings_in "$project_policy" | awk -v m="$member" '$2 == m && $1 ~ /^roles\/secretmanager\./ { print $1 }')
done

echo
if [[ "$failures" -gt 0 ]]; then
  echo "check-iam: $failures failure(s)"
  exit 1
fi
echo "check-iam: pass"
