#!/usr/bin/env bash
# Finds bot work on main that the Director of Engineering has not done yet: orca/ changes not applied,
# repo bots that appeared on this server since the last apply, and repo bots still missing.
#
#   orca-changes.sh               check: fetch origin/main; exit 0 and print what needs a run, or exit 1
#                                 and print nothing when there is nothing to do
#   orca-changes.sh --record [SHA]  record SHA (default: the checkout's HEAD) as applied, and the bots on this
#                                 server as known; run only after apply.mjs succeeds
#   orca-changes.sh --offered NAME...  record that a Create bot card was just offered for each NAME
#   orca-changes.sh --last        print the last applied commit (empty if none)
#
# Used as the --precheck of the "GitHub: PR merged in grokbot-demo (apply bots)" automation. Orca runs the
# model only when a precheck exits 0, so a quiet exit 1 skips the run. Exit codes: 0 = something to do,
# 1 = nothing to do, 2 = error (the automation skips the run; the error is on stderr).
#
# A check exits 0 when any of these holds:
# - orca/ changed on origin/main since the last applied commit.
# - A bot defined in orca/bots/*/definition.json (on origin/main) is on this server but was not when the
#   last apply was recorded: it was just created, so its SOUL, skills and automations need writing.
# - A repo bot is missing from this server and no Create bot card was offered for it in the last
#   DOE_REOFFER_HOURS (default 24) hours.
# Re-offer rule: the run offers a card for every bot apply.mjs lists as missing and records it with
# --offered. The precheck then stays quiet about that bot for DOE_REOFFER_HOURS, so an ignored card is
# offered again once a day, not every 10 minutes. When the owner asks for a missing bot, the Director
# offers it again right away (SOUL.md). A bot drops out of offered-bots once it exists.
#
# State, in the bot's .state/ folder (apply.mjs never writes there):
# - last-applied-sha: the last applied commit.
#   - First run with no state file: record origin/main. Changes merged before that are not applied by
#     this automation; apply them by hand once (orca/README.md, new VM steps).
#   - origin/main moved without touching orca/: record the new commit.
#   - origin/main moved and orca/ changed: exit 0 and record nothing; the run records after a good apply.
# - known-bots: bot names on this server at the last --record, one per line. With no file, the check
#   writes the current list as the baseline. The check removes names no longer on the server, so a bot
#   deleted and created again counts as new.
# - offered-bots: "<epoch seconds><TAB><name>" per line, the last card offered for each missing bot.
# Bots on the server come from `orca bot list --json`, the same list apply.mjs uses.
# Only reads git: it never pulls, checks out or changes the checkout.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="${DOE_REPO_DIR:-/var/lib/orca/workspace/grokbot-demo}"
STATE="${DOE_STATE_DIR:-$here/../.state}"
BRANCH="${DOE_BRANCH:-main}"
WATCH="orca/"
REOFFER_HOURS="${DOE_REOFFER_HOURS:-24}"
file="$STATE/last-applied-sha"
known_file="$STATE/known-bots"
offered_file="$STATE/offered-bots"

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

die() { echo "orca-changes: $*" >&2; exit 2; }
# write FILE: replace FILE with stdin atomically.
write() { mkdir -p "$STATE"; cat >"$1.tmp" && mv "$1.tmp" "$1"; }
record() { printf '%s\n' "$1" | write "$file"; }
last() { [[ -f "$file" ]] && tr -d '[:space:]' <"$file" || true; }
now() { echo "${DOE_NOW:-$(date +%s)}"; }

# Bot names on this server, one per line, sorted.
live_bots() {
  local out
  out="$("${ORCA[@]}" bot list --json 2>/dev/null)" || die "orca bot list failed"
  jq -er '.result.bots | map(.name) | sort | .[]' <<<"$out" 2>/dev/null \
    || { jq -e '.result.bots == []' <<<"$out" >/dev/null 2>&1 || die "orca bot list: unexpected output"; }
}

[[ -d "$REPO/.git" ]] || die "no git checkout at $REPO"
g() { git -C "$REPO" "$@"; }

# Bot names defined in orca/bots/*/definition.json at a commit, one per line, sorted.
repo_bots() {
  local dir
  while IFS= read -r dir; do
    g cat-file -e "$1:$dir/definition.json" 2>/dev/null || continue
    g show "$1:$dir/definition.json" | jq -er .name || die "bad $dir/definition.json at ${1:0:12}"
  done < <(g ls-tree -d --name-only "$1" orca/bots/) | sort
}

# Drop offered-bots lines for bots that now exist ($1: live names).
prune_offered() {
  [[ -f "$offered_file" ]] || return 0
  awk -F'\t' 'NR==FNR { live[$0]=1; next } !($2 in live)' <(printf '%s\n' "$1") "$offered_file" | write "$offered_file"
}

case "${1:-}" in
  --record)
    sha="${2:-$(g rev-parse HEAD)}"
    sha="$(g rev-parse --verify --quiet "$sha^{commit}")" || die "not a commit: ${2:-HEAD}"
    live="$(live_bots)"
    record "$sha"
    printf '%s\n' "$live" | sed '/^$/d' | write "$known_file"
    prune_offered "$live"
    echo "recorded $sha"; exit 0 ;;
  --offered)
    shift; (($#)) || die "--offered needs at least one bot name"
    t="$(now)"
    { [[ -f "$offered_file" ]] && awk -F'\t' 'NR==FNR { skip[$0]=1; next } !($2 in skip)' <(printf '%s\n' "$@") "$offered_file"
      for n in "$@"; do printf '%s\t%s\n' "$t" "$n"; done; } | write "$offered_file"
    echo "recorded offer: $*"; exit 0 ;;
  --last) last; echo; exit 0 ;;
  "") ;;
  *) die "usage: orca-changes.sh [--record [SHA] | --offered NAME... | --last]" ;;
esac

g fetch --quiet origin "$BRANCH" || die "git fetch origin $BRANCH failed in $REPO"
new="$(g rev-parse --verify "origin/$BRANCH")" || die "no origin/$BRANCH in $REPO"
old="$(last)"
report=()

# 1. orca/ changes since the last applied commit.
if [[ -z "$old" ]]; then
  record "$new"
elif [[ "$old" != "$new" ]]; then
  g cat-file -e "$old^{commit}" 2>/dev/null || die "last applied commit $old is not in $REPO (history rewritten?); fix $file by hand"
  changed="$(g diff --name-only "$old" "$new" -- "$WATCH")"
  if [[ -z "$changed" ]]; then
    record "$new"
  else
    report+=("origin/$BRANCH moved ${old:0:12}..${new:0:12} and changed $(wc -l <<<"$changed") file(s) under $WATCH:")
    report+=("$(head -n 40 <<<"$changed")")
  fi
fi

# 2. Repo bots that appeared since the last apply, and repo bots still missing.
repo="$(repo_bots "$new")"
live="$(live_bots)"
if [[ ! -f "$known_file" ]]; then
  printf '%s\n' "$live" | sed '/^$/d' | write "$known_file"
else
  # Forget bots that are gone, so one created again counts as new.
  grep -Fxf <(printf '%s\n' "$live") "$known_file" | write "$known_file" || true
fi
prune_offered "$live"

appeared=(); missing=()
while IFS= read -r name; do
  [[ -n "$name" ]] || continue
  if grep -Fxq -- "$name" <<<"$live"; then
    grep -Fxq -- "$name" "$known_file" || appeared+=("$name")
  else
    at=""; [[ -f "$offered_file" ]] && at="$(awk -F'\t' -v n="$name" '$2 == n { at = $1 } END { print at }' "$offered_file")"
    if [[ -z "$at" ]] || (( $(now) - at >= REOFFER_HOURS * 3600 )); then missing+=("$name"); fi
  fi
done <<<"$repo"

if ((${#appeared[@]})); then
  report+=("Repo bot(s) created on this server since the last apply (apply writes their files and automations):")
  for n in "${appeared[@]}"; do report+=("  $n"); done
fi
if ((${#missing[@]})); then
  report+=("Repo bot(s) still missing, no Create bot card offered in the last ${REOFFER_HOURS}h (offer them):")
  for n in "${missing[@]}"; do report+=("  $n"); done
fi

((${#report[@]})) || exit 1
printf '%s\n' "${report[@]}"
exit 0
