#!/usr/bin/env bash
# Offline tests for the Director of Engineering's orca-changes.sh (the apply-bots precheck).
# No GitHub or Orca calls: "origin" is a local bare repo in a temp folder.
#   bash orca/tests/director-of-engineering/run-tests.sh
set -uo pipefail
t="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; script="$t/../../bots/director-of-engineering/bin/orca-changes.sh"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export DOE_REPO_DIR="$tmp/checkout" DOE_STATE_DIR="$tmp/state"

git init -q --bare -b main "$tmp/origin.git"
git clone -q "$tmp/origin.git" "$tmp/dev" 2>/dev/null
commit() { mkdir -p "$tmp/dev/$(dirname "$1")"; echo "$RANDOM" >>"$tmp/dev/$1"; git -C "$tmp/dev" add -A; git -C "$tmp/dev" commit -qm "$1"; git -C "$tmp/dev" push -q origin main; git -C "$tmp/dev" rev-parse HEAD; }
first="$(commit README.md)"
git clone -q "$tmp/origin.git" "$DOE_REPO_DIR"
oc() { bash "$script" "$@"; }

out="$(oc 2>&1)"; rc=$?
[[ $rc == 1 && -z "$out" && "$(oc --last)" == "$first" ]] && ok "first run records origin/main, prints nothing and skips the model" || bad "first run rc=$rc out=$out last=$(oc --last)"

out="$(oc 2>&1)"; rc=$?
[[ $rc == 1 && -z "$out" ]] && ok "origin/main unchanged: nothing to do" || bad "unchanged rc=$rc out=$out"

other="$(commit services/x.ts)"
out="$(oc 2>&1)"; rc=$?
[[ $rc == 1 && -z "$out" && "$(oc --last)" == "$other" ]] && ok "a merge outside orca/ is recorded and skips the model" || bad "non-orca rc=$rc out=$out last=$(oc --last)"

commit orca/bots/reviewer/SOUL.md >/dev/null; c2="$(commit docs/notes.md)"
out="$(oc 2>&1)"; rc=$?
[[ $rc == 0 && "$out" == *"orca/bots/reviewer/SOUL.md"* && "$out" != *docs/notes.md* && "$(oc --last)" == "$other" ]] \
  && ok "an orca/ change (even under a later non-orca commit) runs the model and records nothing yet" || bad "orca change rc=$rc out=$out last=$(oc --last)"
out="$(oc 2>&1)"; rc=$?
[[ $rc == 0 ]] && ok "it keeps asking until the run records the apply" || bad "not re-offered rc=$rc"

git -C "$DOE_REPO_DIR" pull -q --ff-only
out="$(oc --record)"; [[ "$(oc --last)" == "$c2" ]] && ok "--record defaults to the checkout's HEAD" || bad "record HEAD: $out last=$(oc --last)"
out="$(oc 2>&1)"; rc=$?; [[ $rc == 1 && -z "$out" ]] && ok "after the record, nothing to do" || bad "after record rc=$rc out=$out"

oc --record "$first" >/dev/null; [[ "$(oc --last)" == "$first" ]] && ok "--record SHA records that commit" || bad "record sha"
out="$(oc --record nope 2>&1)"; rc=$?; [[ $rc == 2 && "$(oc --last)" == "$first" ]] && ok "--record refuses a bad SHA and keeps the state" || bad "bad record rc=$rc"

echo deadbeefdeadbeefdeadbeefdeadbeefdeadbeef >"$DOE_STATE_DIR/last-applied-sha"
out="$(oc 2>&1)"; rc=$?; [[ $rc == 2 && "$out" == *"not in"* ]] && ok "an unknown last commit is an error (run skipped), not a silent apply" || bad "unknown sha rc=$rc out=$out"

out="$(DOE_REPO_DIR="$tmp/none" oc 2>&1)"; rc=$?; [[ $rc == 2 ]] && ok "no checkout is an error" || bad "no checkout rc=$rc"
git -C "$DOE_REPO_DIR" remote set-url origin "$tmp/missing.git"
oc --record "$c2" >/dev/null; out="$(oc 2>&1)"; rc=$?; [[ $rc == 2 && "$out" == *"fetch"* ]] && ok "a failed fetch is an error (run skipped)" || bad "fetch fail rc=$rc out=$out"

[[ $fail == 0 ]] && echo "all director-of-engineering tests passed"
exit $fail
