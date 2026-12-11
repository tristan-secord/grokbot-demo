#!/usr/bin/env bash
# Finds plans merged to main that the Orca EM has not broken down into tickets yet (ENG-60).
#
#   plan-changes.sh               check: fetch origin/main; exit 0 and print the plan files added or changed
#                                 since the last recorded commit, or exit 1 and print nothing when there are none
#   plan-changes.sh --record [SHA]  record SHA (default: origin/main) as broken down; run only after ticket-breakdown
#   plan-changes.sh --last        print the last recorded commit (empty if none)
#
# Used as the --precheck of the "Plan merged in grokbot-demo (ticket breakdown)" automation. Orca has no
# GitHub trigger filtered to a path, and runs a precheck only before scheduled runs, so the automation is a
# 10-minute schedule and this script is the path filter. Orca runs the model only when a precheck exits 0.
# Exit codes: 0 = a plan was merged, 1 = nothing to do, 2 = error (the run is skipped; the error is on stderr).
#
# A plan is grokbot/plans/<name>.md, added or modified; _template.md and deleted files do not count.
#
# State: one file, $STATE/plans-last-sha, in the bot's .state/ folder (apply.mjs never writes there).
# - First run with no state file: record origin/main and exit 1. Plans merged before that are not offered.
# - origin/main moved without a plan change: record the new commit and exit 1, so the model does not start.
# - origin/main moved with a plan change: exit 0 and record nothing; the run records after the breakdown,
#   so one merge wakes the EM once, and a run that fails before recording is offered again.
# Only reads git: it never pulls, checks out or changes the checkout.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="${PLANS_REPO_DIR:-/var/lib/orca/workspace/grokbot-demo}"
STATE="${ALERTS_EM_STATE_DIR:-$here/../.state}"
BRANCH="${PLANS_BRANCH:-main}"
file="$STATE/plans-last-sha"

die() { echo "plan-changes: $*" >&2; exit 2; }
record() { mkdir -p "$STATE"; printf '%s\n' "$1" >"$file.tmp" && mv "$file.tmp" "$file"; }
last() { [[ -f "$file" ]] && tr -d '[:space:]' <"$file" || true; }

[[ -d "$REPO/.git" ]] || die "no git checkout at $REPO"
g() { git -C "$REPO" "$@"; }

case "${1:-}" in
  --record)
    sha="${2:-origin/$BRANCH}"
    sha="$(g rev-parse --verify --quiet "$sha^{commit}")" || die "not a commit: ${2:-origin/$BRANCH}"
    record "$sha"; echo "recorded $sha"; exit 0 ;;
  --last) last; echo; exit 0 ;;
  "") ;;
  *) die "usage: plan-changes.sh [--record [SHA] | --last]" ;;
esac

g fetch --quiet origin "$BRANCH" || die "git fetch origin $BRANCH failed in $REPO"
new="$(g rev-parse --verify "origin/$BRANCH")" || die "no origin/$BRANCH in $REPO"
old="$(last)"

if [[ -z "$old" ]]; then
  record "$new"; exit 1
fi
[[ "$old" == "$new" ]] && exit 1
g cat-file -e "$old^{commit}" 2>/dev/null || die "last recorded commit $old is not in $REPO (history rewritten?); fix $file by hand"

changed="$(g diff --name-only --diff-filter=AM "$old" "$new" -- 'grokbot/plans/*.md' \
  | grep -E '^grokbot/plans/[^/]+\.md$' | grep -v '^grokbot/plans/_template\.md$' || true)"
if [[ -z "$changed" ]]; then
  record "$new"; exit 1
fi
echo "origin/$BRANCH moved ${old:0:12}..${new:0:12}; record with: bash bin/plan-changes.sh --record $new"
echo "plan(s) added or changed:"
head -n 20 <<<"$changed"
exit 0
