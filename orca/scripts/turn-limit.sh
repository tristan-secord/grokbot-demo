#!/usr/bin/env bash
# Flags ticket chats that pass N turns without a pull request (ENG-61). A script, not a model.
#
#   turn-limit.sh             check every open ticket chat of the bot and flag the runaway ones
#   turn-limit.sh --dry-run   print what would be flagged; change nothing
#
# Rules (approved by the owner, via the Orca EM):
#   - A ticket chat is an open chat of bot TURN_LIMIT_BOT (default Developer) whose title holds a
#     ticket id such as ENG-61.
#   - One agent reply is one turn: the assistant messages in `orca agent read <chat> --json`.
#   - The chat has a PR when branch dev/<ticket id lower-case> has a pull request in any state.
#   - N is maxTurns in orca/config/turn-limit.json (TURN_LIMIT_CONFIG overrides the path).
#     A chat with more than N turns and no PR is flagged.
#   - `orca agent read` returns at most the newest 100 entries. When the history is cut off
#     ("limited") the chat is treated as over the limit.
#   - Flag = set the chat's Orca item to Needs you (the item linked to the chat, else the open
#     item titled "<ID>: ..."; if there is none, one is added for the bot and chat). An item that
#     is already Needs you is left alone, so a second run does not flag twice.
#
# Output: one line per flagged chat, "<ID>\t<turns>\t<chat id>\t<item>". Exit 0 when the check ran
# (flagged or not), 2 on an error (bad config, Orca or GitHub unreachable). Never prints a secret.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${TURN_LIMIT_CONFIG:-$here/../config/turn-limit.json}"
BOT="${TURN_LIMIT_BOT:-Developer}"
REPO="${TURN_LIMIT_REPO:-tristan-secord/grokbot-demo}"
BRANCH_PREFIX="${DEV_BRANCH_PREFIX:-dev/}"
READ_LIMIT=100

# The Orca CLI: ORCA_CLI (tests), else ORCA_CLI_COMMAND, else orca / orca-ide on PATH, else the install path.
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
GH="${GH_CLI:-gh}"

dry=0
while (($#)); do
  case "$1" in
    --dry-run) dry=1 ;;
    -h|--help) sed -n '2,22p' "$0"; exit 0 ;;
    *) echo "turn-limit: unknown argument $1" >&2; exit 2 ;;
  esac
  shift
done

die() { echo "turn-limit: $*" >&2; exit 2; }

[[ -f "$CONFIG" ]] || die "config not found: $CONFIG"
max="$(jq -r '.maxTurns // empty' "$CONFIG" 2>/dev/null)" || die "config is not valid JSON: $CONFIG"
[[ "$max" =~ ^[1-9][0-9]*$ ]] || die "maxTurns must be a positive integer in $CONFIG"

chats="$("${ORCA[@]}" bot chats --bot "$BOT" --json 2>/dev/null)" || die "orca bot chats failed"
jq -e '.ok == true' <<<"$chats" >/dev/null || die "orca bot chats returned an error"

items="$("${ORCA[@]}" bot item list --bot "$BOT" --limit 100 --json 2>/dev/null)" || die "orca bot item list failed"
jq -e '.ok == true' <<<"$items" >/dev/null || die "orca bot item list returned an error"

# "<chat id>\t<ticket id>" for every open chat whose title holds a ticket id.
list="$(jq -r '.result.chats[] | select(.closed != true)
  | ((.title // "") | [match("\\b[A-Z][A-Z0-9]*-[0-9]+\\b").string][0]) as $t
  | select($t != null) | "\(.id)\t\($t)"' <<<"$chats")" || die "could not read the chat list"
rows=(); [[ -n "$list" ]] && mapfile -t rows <<<"$list"

for row in "${rows[@]}"; do
  chat="${row%%$'\t'*}"; ticket="${row#*$'\t'}"

  read_json="$("${ORCA[@]}" agent read "orca_session_id:$chat" --limit "$READ_LIMIT" --json 2>/dev/null)" \
    || die "orca agent read failed for $ticket ($chat)"
  jq -e '.ok == true' <<<"$read_json" >/dev/null || die "orca agent read returned an error for $ticket ($chat)"
  turns="$(jq '[.result.entries[] | select(.kind == "message" and .role == "assistant")] | length' <<<"$read_json")"
  limited="$(jq -r '.result.limited == true' <<<"$read_json")"

  over=0; shown="$turns"
  if ((turns > max)); then over=1; fi
  if [[ "$limited" == true ]]; then over=1; shown="${turns}+"; fi
  ((over)) || continue

  branch="${BRANCH_PREFIX}$(tr '[:upper:]' '[:lower:]' <<<"$ticket")"
  prs="$("$GH" pr list --repo "$REPO" --head "$branch" --state all --json number --jq length 2>/dev/null)" \
    || die "gh pr list failed for $branch"
  [[ "$prs" =~ ^[0-9]+$ ]] || die "gh pr list gave an unexpected answer for $branch"
  ((prs == 0)) || continue

  item="$(jq -r --arg c "$chat" --arg p "$ticket:" '
    [.result.items[] | select(.status != "done" and .status != "canceled")] as $open
    | ([$open[] | select(.chat.id? == $c)] + [$open[] | select(.title | startswith($p))])[0]
    | if . == null then "" else "\(.number)\t\(.status)" end' <<<"$items")"
  num="${item%%$'\t'*}"; status="${item#*$'\t'}"

  if [[ -n "$item" && "$status" == needs-you ]]; then
    continue   # already flagged
  fi
  note="$ticket: $shown turns in chat $chat and no pull request on $branch (limit $max)."
  if ((dry)); then
    printf '%s\t%s\t%s\t%s\n' "$ticket" "$shown" "$chat" "${num:-new}"
    continue
  fi
  if [[ -z "$item" ]]; then
    added="$("${ORCA[@]}" bot item add --for "bot:$BOT" --chat "$chat" --title "$ticket: turn limit passed without a PR" \
      --done-means "A pull request for $ticket is open, or the owner has decided what to do with this chat." --json 2>/dev/null)" \
      || die "orca bot item add failed for $ticket"
    num="$(jq -r '.result.item.number // .result.number // empty' <<<"$added")"
    [[ "$num" =~ ^[0-9]+$ ]] || die "orca bot item add gave no item number for $ticket"
  fi
  "${ORCA[@]}" bot item set "$num" --status needs-you --note "$note" >/dev/null 2>&1 \
    || die "orca bot item set failed for $ticket (item $num)"
  printf '%s\t%s\t%s\t%s\n' "$ticket" "$shown" "$chat" "$num"
done
exit 0
