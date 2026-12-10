#!/usr/bin/env bash
# Finds bot definition changes on main that the Director of Engineering has not applied yet.
#
#   orca-changes.sh               check: fetch origin/main; exit 0 and print the orca/ files changed since
#                                 the last applied commit, or exit 1 and print nothing when there is nothing to apply
#   orca-changes.sh --record [SHA]  record SHA (default: the checkout's HEAD) as applied; run only after apply.mjs succeeds
#   orca-changes.sh --last        print the last applied commit (empty if none)
#
# Used as the --precheck of the "GitHub: PR merged in grokbot-demo (apply bots)" automation. Orca runs the
# model only when a precheck exits 0, so a quiet exit 1 skips the run. Exit codes: 0 = orca/ changed,
# 1 = nothing to do, 2 = error (the automation skips the run; the error is on stderr).
#
# State: one file, $STATE/last-applied-sha, in the bot's .state/ folder (apply.mjs never writes there).
# - First run with no state file: record origin/main and exit 1. Changes merged before that are not
#   applied by this automation; apply them by hand once (orca/README.md, new VM steps).
# - origin/main moved without touching orca/: record the new commit and exit 1 (nothing to apply).
# - origin/main moved and orca/ changed: exit 0 and record nothing; the run records after a good apply.
# Only reads git: it never pulls, checks out or changes the checkout.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="${DOE_REPO_DIR:-/var/lib/orca/workspace/grokbot-demo}"
STATE="${DOE_STATE_DIR:-$here/../.state}"
BRANCH="${DOE_BRANCH:-main}"
WATCH="orca/"
file="$STATE/last-applied-sha"

die() { echo "orca-changes: $*" >&2; exit 2; }
record() { mkdir -p "$STATE"; printf '%s\n' "$1" >"$file.tmp" && mv "$file.tmp" "$file"; }
last() { [[ -f "$file" ]] && tr -d '[:space:]' <"$file" || true; }

[[ -d "$REPO/.git" ]] || die "no git checkout at $REPO"
g() { git -C "$REPO" "$@"; }

case "${1:-}" in
  --record)
    sha="${2:-$(g rev-parse HEAD)}"
    sha="$(g rev-parse --verify --quiet "$sha^{commit}")" || die "not a commit: ${2:-HEAD}"
    record "$sha"; echo "recorded $sha"; exit 0 ;;
  --last) last; echo; exit 0 ;;
  "") ;;
  *) die "usage: orca-changes.sh [--record [SHA] | --last]" ;;
esac

g fetch --quiet origin "$BRANCH" || die "git fetch origin $BRANCH failed in $REPO"
new="$(g rev-parse --verify "origin/$BRANCH")" || die "no origin/$BRANCH in $REPO"
old="$(last)"

if [[ -z "$old" ]]; then
  record "$new"; exit 1
fi
[[ "$old" == "$new" ]] && exit 1
g cat-file -e "$old^{commit}" 2>/dev/null || die "last applied commit $old is not in $REPO (history rewritten?); fix $file by hand"

changed="$(g diff --name-only "$old" "$new" -- "$WATCH")"
if [[ -z "$changed" ]]; then
  record "$new"; exit 1
fi
echo "origin/$BRANCH moved ${old:0:12}..${new:0:12} and changed $(wc -l <<<"$changed") file(s) under $WATCH:"
head -n 40 <<<"$changed"
exit 0
