#!/usr/bin/env bash
# Lists open pull requests the Reviewer has not reviewed yet, oldest first.
#
#   pending-prs.sh            check only: print the candidates, exit 0 if any, 1 if none
#   pending-prs.sh --claim    print the first candidate and record a claim lock, exit 0/1
#   pending-prs.sh --max N    print up to N candidates (default 1)
#
# Used as the --precheck of the "Review new PRs (sweep)" automation (check only) and by
# the review-sweep skill (--claim). Exit codes: 0 = something to review, 1 = nothing,
# 2 = error (the automation skips the run). Reads GH_TOKEN from the environment; never
# prints it. Safe to run any number of times: check-only mode changes nothing.
#
# A pull request is skipped when it is a draft, was created before REVIEW_SINCE, carries
# review-round-1 / Approved / Requires Human Review, already has a review or comment with
# the marker "reviewer-bot sha=<current head SHA>", or has a claim lock newer than
# REVIEWER_LOCK_MINUTES for that number and head SHA.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
[[ -f "$here/pending-prs.conf" ]] && . "$here/pending-prs.conf"

REPO="${REVIEW_REPO:-tristan-secord/grokbot-demo}"
SINCE="${REVIEW_SINCE:-}"
LOCK_MIN="${REVIEWER_LOCK_MINUTES:-45}"
STATE="${REVIEWER_STATE_DIR:-$here/../.state}"
MAX=1
CLAIM=0

while (($#)); do
  case "$1" in
    --claim) CLAIM=1 ;;
    --max) MAX="${2:?--max needs a number}"; shift ;;
    *) echo "pending-prs: unknown argument $1" >&2; exit 2 ;;
  esac
  shift
done

if [[ -z "$SINCE" ]]; then
  echo "pending-prs: REVIEW_SINCE is not set (expected in pending-prs.conf); refusing to sweep every old PR" >&2
  exit 2
fi
for tool in gh jq; do
  command -v "$tool" >/dev/null || { echo "pending-prs: $tool is required" >&2; exit 2; }
done

list="$(gh pr list -R "$REPO" --state open --limit 100 \
  --json number,headRefOid,isDraft,createdAt,title,labels)" || { echo "pending-prs: gh pr list failed" >&2; exit 2; }

candidates="$(jq -r --arg since "$SINCE" '
  [ .[]
    | select(.isDraft | not)
    | select(.createdAt >= $since)
    | select([.labels[].name] | map(IN("review-round-1","Approved","Requires Human Review")) | any | not)
  ] | sort_by(.createdAt) | .[] | "\(.number)\t\(.headRefOid)\t\(.title)"' <<<"$list")"

found=0
while IFS=$'\t' read -r num sha title; do
  [[ -z "${num:-}" ]] && continue
  ((found >= MAX)) && break
  # A claim lock for this number and head SHA that is still fresh.
  if [[ -d "$STATE" && -n "$(find "$STATE" -maxdepth 1 -name "lock-$num-$sha" -mmin "-$LOCK_MIN" 2>/dev/null)" ]]; then
    continue
  fi
  # An earlier review or comment at this exact head SHA.
  marker="reviewer-bot sha=$sha"
  reviews="$(gh api --paginate "repos/$REPO/pulls/$num/reviews" --jq '.[].body // ""' 2>/dev/null)" || { echo "pending-prs: reviews fetch failed for #$num" >&2; exit 2; }
  comments="$(gh api --paginate "repos/$REPO/issues/$num/comments" --jq '.[].body // ""' 2>/dev/null)" || { echo "pending-prs: comments fetch failed for #$num" >&2; exit 2; }
  if grep -qF "$marker" <<<"$reviews"$'\n'"$comments"; then
    continue
  fi
  printf '%s %s %s\n' "$num" "$sha" "$title"
  found=$((found + 1))
  if ((CLAIM)); then
    mkdir -p "$STATE"
    : >"$STATE/lock-$num-$sha"
  fi
done <<<"$candidates"

((found > 0)) || exit 1
