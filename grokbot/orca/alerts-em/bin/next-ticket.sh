#!/usr/bin/env bash
# Finds the next Alerts ticket the Alerts EM may dispatch to an Orca worker.
#
#   next-ticket.sh                 check only: print candidates, exit 0 if one may be dispatched now, 1 if not
#   next-ticket.sh --claim         print the first candidate and record it as dispatched (local marker), exit 0/1
#   next-ticket.sh --release <ID>  forget a claim (use when the worker could not be started), exit 0
#   next-ticket.sh --in-flight     print the tickets this bot dispatched that are not finished yet, exit 0
#
# Used as the --precheck of the "Pick up next Alerts ticket" automation (check only) and by the
# ticket-dispatch skill (--claim). Exit codes: 0 = a ticket can be dispatched, 1 = nothing to do
# (no candidate, or the in-flight cap is reached), 2 = error (the automation skips the run).
# Reads Linear through the Orca CLI (`orca linear ...`), which uses Orca's own Linear connection on
# this host. Never prints a secret. Check-only mode changes nothing, here or in Linear.
#
# A ticket is a candidate when ALL of these hold:
#   - it is in team ALERTS_TEAM, open, in one of READY_STATES (default "Todo"), and unassigned;
#   - it belongs to Alerts: its Linear project is in ALERTS_PROJECTS, OR it carries a label in
#     ALERTS_LABELS, OR its description has the ticket-breakdown line "**Service:** alerts";
#   - every "blocked by" issue is completed or canceled;
#   - no comment holds the marker "alerts-em:dispatched", and there is no local claim marker for it.
# At most MAX_IN_FLIGHT (default 1) dispatched tickets may be unfinished at once. A dispatched
# ticket stops counting once it is completed/canceled in Linear or its branch
# alerts-em/<id> has a merged pull request (checked with gh).
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
[[ -f "$here/next-ticket.conf" ]] && . "$here/next-ticket.conf"

TEAM="${ALERTS_TEAM:-ENG}"
PROJECTS="${ALERTS_PROJECTS:-Position Alerts}"   # comma-separated Linear project names
LABELS="${ALERTS_LABELS:-alerts}"                # comma-separated Linear label names
READY="${READY_STATES:-Todo}"                    # comma-separated Linear state names
MAX_IN_FLIGHT="${MAX_IN_FLIGHT:-1}"
REPO="${ALERTS_REPO:-tristan-secord/grokbot-demo}"
STATE="${ALERTS_EM_STATE_DIR:-$here/../.state}"
MARKER="alerts-em:dispatched"

# The Orca CLI: ORCA_CLI (tests), else the launcher Orca injects into bot and worker sessions
# (ORCA_CLI_COMMAND), else orca / orca-ide on PATH, else the server's install path.
if [[ -n "${ORCA_CLI:-}" ]]; then
  read -r -a ORCA <<<"$ORCA_CLI"
elif [[ -n "${ORCA_CLI_COMMAND:-}" ]]; then
  ORCA=("$ORCA_CLI_COMMAND")
elif command -v orca >/dev/null 2>&1; then
  ORCA=(orca)
elif command -v orca-ide >/dev/null 2>&1; then
  ORCA=(orca-ide)
else
  ORCA=(/opt/orca/bin/orca-ide)
fi

mode=check
release_id=""
while (($#)); do
  case "$1" in
    --claim) mode=claim ;;
    --in-flight) mode=inflight ;;
    --release) mode=release; release_id="${2:?--release needs a ticket id}"; shift ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "next-ticket: unknown argument $1" >&2; exit 2 ;;
  esac
  shift
done

if [[ "$mode" == release ]]; then
  rm -f "$STATE/dispatched-$release_id"
  echo "next-ticket: released $release_id"
  exit 0
fi

linear() { "${ORCA[@]}" linear "$@" 2>/dev/null; }
issue_json() { linear issue "$1" "${@:2}" --json; }

# Tickets this bot already dispatched that are not finished (completed or canceled) in Linear.
in_flight=()
if [[ -d "$STATE" ]]; then
  for f in "$STATE"/dispatched-*; do
    [[ -e "$f" ]] || continue
    id="${f##*/dispatched-}"
    j="$(issue_json "$id")" || { echo "next-ticket: could not read $id from Linear" >&2; exit 2; }
    type="$(jq -r '.result.issue.state.type // ""' <<<"$j")"
    # A merged pull request from the worker's branch frees the slot too (the EM then sets Done).
    if [[ "$type" != completed && "$type" != canceled ]] && command -v gh >/dev/null 2>&1; then
      merged="$(gh pr list --repo "$REPO" --head "alerts-em/${id,,}" --state merged --json number --jq 'length' 2>/dev/null || echo 0)"
      [[ "$merged" =~ ^[1-9] ]] && type=merged
    fi
    if [[ "$type" != completed && "$type" != canceled && "$type" != merged ]]; then
      in_flight+=("$id $(jq -r '.result.issue.state.name // "?"' <<<"$j") $(jq -r '.result.issue.title // ""' <<<"$j")")
    fi
  done
fi
if [[ "$mode" == inflight ]]; then
  ((${#in_flight[@]})) && printf '%s\n' "${in_flight[@]}"
  exit 0
fi
if ((${#in_flight[@]} >= MAX_IN_FLIGHT)); then
  echo "next-ticket: in-flight cap reached (${#in_flight[@]}/$MAX_IN_FLIGHT): ${in_flight[*]}" >&2
  exit 1
fi

list="$(linear list --filter open --team "$TEAM" --limit 100 --json)" || { echo "next-ticket: orca linear list failed (is Linear connected on this host?)" >&2; exit 2; }
[[ "$(jq -r '.ok // false' <<<"$list")" == true ]] || { echo "next-ticket: orca linear list returned an error" >&2; exit 2; }

# Open, ready, unassigned issues in the team, oldest first by identifier number.
candidates="$(jq -r --arg ready "$READY" '
  ($ready | split(",") | map(ascii_downcase | gsub("^ +| +$"; ""))) as $r
  | [.result.issues[]
     | select(.assignee == null)
     | select((.state.name // "" | ascii_downcase) as $s | $r | index($s))]
  | sort_by(.identifier | capture("-(?<n>[0-9]+)$").n | tonumber)
  | .[] | [.identifier, (.project.name // ""), .title] | @tsv' <<<"$list")"

in_list() { # in_list <needle> <comma list>  (case-insensitive, trims spaces)
  local needle="${1,,}" item
  IFS=',' read -r -a items <<<"$2"
  for item in "${items[@]}"; do
    item="${item#"${item%%[![:space:]]*}"}"; item="${item%"${item##*[![:space:]]}"}"
    [[ -n "$item" && "${item,,}" == "$needle" ]] && return 0
  done
  return 1
}

found=0
while IFS=$'\t' read -r id project title; do
  [[ -z "${id:-}" ]] && continue
  [[ -e "$STATE/dispatched-$id" ]] && continue
  j="$(issue_json "$id" --relations --comments)" || { echo "next-ticket: could not read $id" >&2; exit 2; }

  # Belongs to Alerts?
  alerts=0
  in_list "$project" "$PROJECTS" && alerts=1
  if ((!alerts)); then
    while IFS= read -r label; do in_list "$label" "$LABELS" && alerts=1; done < <(jq -r '.result.issue.labels[]? | (.name? // .)' <<<"$j")
  fi
  if ((!alerts)) && jq -e '(.result.issue.description // "") | test("\\*\\*Service:\\*\\*\\s*(`)?(services/)?alerts\\b"; "i")' <<<"$j" >/dev/null; then
    alerts=1
  fi
  ((alerts)) || continue

  # Already dispatched (marker comment left by an earlier run)?
  if jq -e --arg m "$MARKER" '[.result.comments[]? | (.body // "")] | any(contains($m))' <<<"$j" >/dev/null; then
    continue
  fi

  # Every blocker finished?
  blocked=0
  while IFS= read -r blocker; do
    [[ -z "$blocker" ]] && continue
    bj="$(issue_json "$blocker")" || { echo "next-ticket: could not read blocker $blocker" >&2; exit 2; }
    btype="$(jq -r '.result.issue.state.type // ""' <<<"$bj")"
    [[ "$btype" == completed || "$btype" == canceled ]] || { blocked=1; break; }
  done < <(jq -r '.result.relations[]? | select(.relationship == "blockedBy") | .relatedIssue.identifier' <<<"$j")
  ((blocked)) && continue

  url="$(jq -r '.result.issue.url // ""' <<<"$j")"
  printf '%s\t%s\t%s\n' "$id" "$title" "$url"
  found=1
  if [[ "$mode" == claim ]]; then
    mkdir -p "$STATE"
    date -u +%Y-%m-%dT%H:%M:%SZ >"$STATE/dispatched-$id"
  fi
  break   # one ticket per run
done <<<"$candidates"

((found)) || exit 1
