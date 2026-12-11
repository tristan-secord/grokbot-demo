#!/usr/bin/env bash
# Watchdog for Claude Managed Agents sessions. Dry run by default: it only reports.
# With --enforce it denies paused tool calls and stops sessions over the time or turn cap.
# Exit 0: all fine. Exit 2: a session was over a cap. Exit 1: usage or API error.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/managed-agents/lib.sh
source "$here/lib.sh"

usage() {
  cat <<'EOF'
Usage: watchdog.sh [--max-minutes N] [--max-turns N] [--enforce] [--json]

  --max-minutes N  wall-clock cap per session (default 60)
  --max-turns N    agent.message cap per session (default 30)
  --enforce        deny paused tool calls; interrupt and archive sessions over a cap
                   (default is a dry run that changes nothing)
  --json           print a JSON array instead of one line per session

Key: MA_API_KEY, or ANTHROPIC_API_KEY. API base: MA_API_BASE.
EOF
}

max_minutes=60
max_turns=30
enforce=0
json=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --max-minutes) max_minutes="${2:-}"; shift 2 ;;
    --max-turns) max_turns="${2:-}"; shift 2 ;;
    --enforce) enforce=1; shift ;;
    --json) json=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 1 ;;
  esac
done
for n in "$max_minutes" "$max_turns"; do
  if ! [[ "$n" =~ ^[0-9]+$ ]]; then
    echo "error: caps must be whole numbers" >&2
    exit 1
  fi
done

ma_require_key

sessions=$(ma_list "/sessions?limit=100")

over_any=0
errors=0
rows=""

while IFS= read -r s <&3; do
  [[ -z "$s" ]] && continue
  if jq -e "($MA_JQ_ARCHIVED) or (.status == \"terminated\")" >/dev/null <<<"$s"; then
    continue
  fi
  id=$(jq -r '.id // ""' <<<"$s")
  if ! ma_valid_id "$id"; then
    echo "warning: skipping session with an unexpected id" >&2
    errors=1
    continue
  fi
  title=$(jq -r '.title // ""' <<<"$s")
  age=$(jq -r '(.created_at // "") as $c
    | if $c == "" then -1
      else ((now - ($c | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601)) / 60 | floor)
      end' <<<"$s")

  events=$(ma_list "/sessions/$id/events?limit=1000")
  turns=$(jq -s '[.[] | select(.type == "agent.message")] | length' <<<"$events")
  pending=$(jq -s -c '
    [.[] | select(.type == "user.tool_confirmation") | .tool_use_id] as $done
    | [.[] | select((.type == "agent.tool_use" or .type == "agent.mcp_tool_use")
                    and .evaluated_permission == "ask")
           | .id | select(. as $i | $done | any(. == $i) | not)]' <<<"$events")
  n_pending=$(jq 'length' <<<"$pending")

  actions=()
  if [[ "$n_pending" -gt 0 ]]; then
    if [[ "$enforce" -eq 1 ]]; then
      body=$(jq -c '{events: [.[] | {type: "user.tool_confirmation", tool_use_id: ., result: "deny"}]}' <<<"$pending")
      if ma_api POST "/sessions/$id/events" "$body" >/dev/null; then
        actions+=("denied $n_pending")
      else
        actions+=("deny-failed")
        errors=1
      fi
    else
      actions+=("would-deny $n_pending")
    fi
  fi

  reasons=()
  if [[ "$age" -gt "$max_minutes" ]]; then
    reasons+=("time")
  fi
  if [[ "$turns" -gt "$max_turns" ]]; then
    reasons+=("turns")
  fi
  if [[ ${#reasons[@]} -gt 0 ]]; then
    over_any=1
    why="over $(IFS=+; echo "${reasons[*]}")"
    if [[ "$enforce" -eq 1 ]]; then
      if ma_api POST "/sessions/$id/events" '{"events":[{"type":"user.interrupt"}]}' >/dev/null \
        && ma_api POST "/sessions/$id/archive" >/dev/null; then
        actions+=("stopped ($why)")
      else
        actions+=("stop-failed ($why)")
        errors=1
      fi
    else
      actions+=("would-stop ($why)")
    fi
  fi
  if [[ ${#actions[@]} -eq 0 ]]; then
    actions=("ok")
  fi
  action=$(IFS=,; echo "${actions[*]}")

  if [[ "$json" -eq 1 ]]; then
    rows+=$(jq -nc --arg id "$id" --arg title "$title" --argjson age "$age" --argjson turns "$turns" \
      --argjson pending "$n_pending" --arg action "$action" \
      '{id: $id, title: $title, age_minutes: $age, turns: $turns, pending_asks: $pending, action: $action}')
    rows+=$'\n'
  else
    age_text="${age}m"
    if [[ "$age" -lt 0 ]]; then
      age_text="?"
    fi
    printf '%s\t%s\tage=%s\tturns=%s\t%s\n' "$id" "$title" "$age_text" "$turns" "$action"
  fi
done 3<<<"$sessions"

if [[ "$json" -eq 1 ]]; then
  jq -s . <<<"$rows"
fi

if [[ "$errors" -eq 1 ]]; then
  exit 1
fi
if [[ "$over_any" -eq 1 ]]; then
  exit 2
fi
