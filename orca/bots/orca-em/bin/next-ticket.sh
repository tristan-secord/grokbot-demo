#!/usr/bin/env bash
# Finds the next Alerts tickets the Alerts EM may hand to the Developer bot.
#
#   next-ticket.sh                  check only: print what could be dispatched or tidied now; exit 0 if anything, 1 if not
#   next-ticket.sh --claim          print the first candidate and record it as dispatched (local claim), exit 0/1
#   next-ticket.sh --claim --all    same, but up to every free slot under the in-flight cap (lead-EM mode)
#   next-ticket.sh --project NAME   also treat Linear project NAME as Alerts for this run (repeatable)
#   next-ticket.sh --only ID --claim  re-hand ONE named ticket your owner explicitly asked for, even if it is already In Progress or
#                                   carries the dispatched marker; still refuses assigned, blocked, finished or over-the-cap tickets
#   next-ticket.sh --in-flight      print the dispatched tickets that are not finished: "<ID> <state> <title>"
#   next-ticket.sh --tidy           print dispatched tickets whose pull request is merged but Linear is not Done: "<ID>\t<PR url>"
#   next-ticket.sh --release <ID>   forget a claim (handoff failed, or ticket Done), exit 0
#
# Used as the --precheck of the "Pick up next Alerts ticket" automation (check only) and by the
# ticket-dispatch skill (--claim). Exit codes: 0 = something to do, 1 = nothing to do (no candidate,
# or the in-flight cap is reached and nothing to tidy), 2 = error (the automation skips the run).
# Reads Linear through the Orca CLI (`orca linear ...`), which uses Orca's own Linear connection on
# this host, and GitHub through `gh` (GH_TOKEN from the environment). Never prints a secret.
# Check-only mode changes nothing, here or in Linear.
#
# A ticket is a candidate when ALL of these hold:
#   - it is in team ALERTS_TEAM, open, in one of READY_STATES (default "Todo"), and unassigned;
#   - it belongs to Alerts: its Linear project is in ALERTS_PROJECTS, OR it carries a label in
#     ALERTS_LABELS, OR its description has the ticket-breakdown line "**Service:** alerts";
#   - every "blocked by" issue is completed or canceled;
#   - no comment holds the marker "alerts-em:dispatched", and there is no local claim for it.
# At most MAX_IN_FLIGHT (default 3; 0 = no cap) dispatched tickets may be unfinished at once. A dispatched
# ticket stops counting once it is completed/canceled in Linear or its branch dev/<id> has a merged
# pull request (checked with gh). Without --all a run takes one ticket.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
[[ -f "$here/next-ticket.conf" ]] && . "$here/next-ticket.conf"

TEAM="${ALERTS_TEAM:-ENG}"
PROJECTS="${ALERTS_PROJECTS:-Position Alerts,Orca Demo}"   # comma-separated Linear project names
LABELS="${ALERTS_LABELS:-alerts}"                          # comma-separated Linear label names
READY="${READY_STATES:-Todo}"                              # comma-separated Linear state names
MAX_IN_FLIGHT="${MAX_IN_FLIGHT:-3}"
REPO="${ALERTS_REPO:-tristan-secord/grokbot-demo}"
BRANCH_PREFIX="${DEV_BRANCH_PREFIX:-dev/}"
STATE="${ALERTS_EM_STATE_DIR:-$here/../.state}"
MARKER="alerts-em:dispatched"

# The Orca CLI: ORCA_CLI (tests), else the launcher Orca injects into bot sessions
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

mode=check; claim=0; all=0; release_id=""; only=""
while (($#)); do
  case "$1" in
    --claim) claim=1 ;;
    --all) all=1 ;;
    --project) PROJECTS="$PROJECTS,${2:?--project needs a name}"; shift ;;
    --only) only="${2:?--only needs a ticket id}"; shift ;;
    --in-flight) mode=inflight ;;
    --tidy) mode=tidy ;;
    --release) mode=release; release_id="${2:?--release needs a ticket id}"; shift ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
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

# Tickets this bot already handed over. in_flight: not finished. tidy: PR merged, Linear not Done yet.
in_flight=(); tidy=()
if [[ -d "$STATE" ]]; then
  for f in "$STATE"/dispatched-*; do
    [[ -e "$f" ]] || continue
    id="${f##*/dispatched-}"
    [[ -n "$only" && "$id" == "$only" ]] && continue   # being re-handed: its old claim does not count
    j="$(issue_json "$id")" || { echo "next-ticket: could not read $id from Linear" >&2; exit 2; }
    type="$(jq -r '.result.issue.state.type // ""' <<<"$j")"
    [[ "$type" == completed || "$type" == canceled ]] && continue
    prs=""
    if command -v gh >/dev/null 2>&1; then
      prs="$(gh pr list --repo "$REPO" --head "${BRANCH_PREFIX}${id,,}" --state merged --json url --jq '.[0].url // empty' 2>/dev/null || true)"
    fi
    if [[ -n "$prs" ]]; then
      tidy+=("$id"$'\t'"$prs")
    else
      in_flight+=("$id $(jq -r '.result.issue.state.name // "?"' <<<"$j") $(jq -r '.result.issue.title // ""' <<<"$j")")
    fi
  done
fi
if [[ "$mode" == inflight ]]; then
  ((${#in_flight[@]})) && printf '%s\n' "${in_flight[@]}"
  exit 0
fi
if [[ "$mode" == tidy ]]; then
  ((${#tidy[@]})) || exit 1
  printf '%s\n' "${tidy[@]}"
  exit 0
fi

# Merged work counts as a free slot (the EM sets it Done on its next run).
# MAX_IN_FLIGHT=0 means no cap: every ready ticket gets a slot.
if ((MAX_IN_FLIGHT == 0)); then
  slots=1000000
else
  slots=$((MAX_IN_FLIGHT - ${#in_flight[@]}))
fi
if ((slots <= 0)); then
  echo "next-ticket: in-flight cap reached (${#in_flight[@]}/$MAX_IN_FLIGHT): ${in_flight[*]}" >&2
  if ((${#tidy[@]}==0)); then exit 1; fi
  slots=0
fi
if ((!all && slots > 1)); then slots=1; fi
want=$slots

if [[ -n "$only" ]]; then
  ((slots > 0)) || { echo "next-ticket: cannot hand over $only: in-flight cap reached" >&2; exit 1; }
  j="$(issue_json "$only" --relations)" || { echo "next-ticket: could not read $only" >&2; exit 2; }
  jq -e '.ok == true' <<<"$j" >/dev/null || { echo "next-ticket: could not read $only" >&2; exit 2; }
  type="$(jq -r '.result.issue.state.type // ""' <<<"$j")"
  if [[ "$type" == completed || "$type" == canceled ]]; then echo "next-ticket: $only is finished" >&2; exit 1; fi
  if [[ "$(jq -r '.result.issue.assignee // empty' <<<"$j")" != "" ]]; then echo "next-ticket: $only is assigned" >&2; exit 1; fi
  while IFS= read -r blocker; do
    [[ -z "$blocker" ]] && continue
    btype="$(issue_json "$blocker" | jq -r '.result.issue.state.type // ""')"
    [[ "$btype" == completed || "$btype" == canceled ]] || { echo "next-ticket: $only is blocked by $blocker" >&2; exit 1; }
  done < <(jq -r '.result.relations[]? | select(.relationship == "blockedBy") | .relatedIssue.identifier' <<<"$j")
  printf '%s\t%s\t%s\n' "$only" "$(jq -r '.result.issue.title' <<<"$j")" "$(jq -r '.result.issue.url // ""' <<<"$j")"
  if ((claim)); then mkdir -p "$STATE"; date -u +%Y-%m-%dT%H:%M:%SZ >"$STATE/dispatched-$only"; fi
  exit 0
fi

list="$(linear list --filter open --team "$TEAM" --limit 100 --json)" || { echo "next-ticket: orca linear list failed (is Linear connected on this host?)" >&2; exit 2; }
[[ "$(jq -r '.ok // false' <<<"$list")" == true ]] || { echo "next-ticket: orca linear list returned an error" >&2; exit 2; }

# Open, ready, unassigned issues in the team, lowest identifier number first.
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
if ((want > 0)); then
  while IFS=$'\t' read -r id project title; do
    [[ -z "${id:-}" ]] && continue
    ((found >= want)) && break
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
    found=$((found + 1))
    if ((claim)); then
      mkdir -p "$STATE"
      date -u +%Y-%m-%dT%H:%M:%SZ >"$STATE/dispatched-$id"
    fi
  done <<<"$candidates"
fi

if ((found == 0)); then
  # Nothing to dispatch; a scheduled run is still worth it when merged work needs tidying.
  if ((!claim)) && ((${#tidy[@]})); then
    printf 'TIDY\t%s\n' "${tidy[@]}"
    exit 0
  fi
  exit 1
fi
