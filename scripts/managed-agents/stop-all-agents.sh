#!/usr/bin/env bash
# Human-only kill switch for Claude Managed Agents.
# Interrupts and archives every session that is not archived. --delete also deletes each one.
# Without --yes it only prints what it would do and exits 1.
# Exit 0: all stopped. Exit 2: at least one call failed. Exit 1: usage, no --yes, or listing failed.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/managed-agents/lib.sh
source "$here/lib.sh"

usage() {
  cat <<'EOF'
Usage: stop-all-agents.sh --yes [--delete]

  --yes     really interrupt and archive every non-archived session
  --delete  also delete each session after it is archived

Key: MA_API_KEY, or ANTHROPIC_API_KEY. API base: MA_API_BASE.
EOF
}

yes=0
delete=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes) yes=1; shift ;;
    --delete) delete=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 1 ;;
  esac
done

ma_require_key

targets=$(ma_list "/sessions?limit=100" | jq -c "select(($MA_JQ_ARCHIVED) | not)")
total=0
if [[ -n "$targets" ]]; then
  total=$(wc -l <<<"$targets")
  total=$((total))
fi

if [[ "$yes" -ne 1 ]]; then
  what="interrupt and archive"
  if [[ "$delete" -eq 1 ]]; then
    what="interrupt, archive and delete"
  fi
  echo "Dry run. Would $what $total session(s):"
  if [[ -n "$targets" ]]; then
    jq -r '"  \(.id)\t\(.title // "")\t\(.status // "")"' <<<"$targets"
  fi
  echo "Re-run with --yes to do it."
  exit 1
fi

interrupted=0
archived=0
deleted=0
failed=0

while IFS= read -r s <&3; do
  [[ -z "$s" ]] && continue
  id=$(jq -r '.id // ""' <<<"$s")
  if ! ma_valid_id "$id"; then
    echo "warning: skipping session with an unexpected id" >&2
    failed=$((failed + 1))
    continue
  fi
  status=$(jq -r '.status // ""' <<<"$s")
  ok=1
  if [[ "$status" != "terminated" ]]; then
    if ma_api POST "/sessions/$id/events" '{"events":[{"type":"user.interrupt"}]}' >/dev/null; then
      interrupted=$((interrupted + 1))
    else
      echo "warning: interrupt failed for $id, archiving anyway" >&2
      ok=0
    fi
  fi
  if ma_api POST "/sessions/$id/archive" >/dev/null; then
    archived=$((archived + 1))
    if [[ "$delete" -eq 1 ]]; then
      if ma_api DELETE "/sessions/$id" >/dev/null; then
        deleted=$((deleted + 1))
      else
        echo "warning: delete failed for $id" >&2
        ok=0
      fi
    fi
  else
    echo "warning: archive failed for $id" >&2
    ok=0
  fi
  if [[ "$ok" -eq 0 ]]; then
    failed=$((failed + 1))
    echo "$id failed"
  else
    echo "$id stopped"
  fi
done 3<<<"$targets"

echo "Sessions: $total. Interrupted: $interrupted. Archived: $archived. Deleted: $deleted. Failed: $failed."
if [[ "$failed" -gt 0 ]]; then
  exit 2
fi
