#!/usr/bin/env bash
# Offline tests for the Director of Engineering's orca-changes.sh (the apply-bots precheck).
# No GitHub or Orca calls: "origin" is a local bare repo in a temp folder, and fake-orca.sh answers
# `orca bot list` from a file of bot names.
#   bash orca/tests/director-of-engineering/run-tests.sh
set -uo pipefail
t="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; script="$t/../../bots/director-of-engineering/bin/orca-changes.sh"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export DOE_REPO_DIR="$tmp/checkout" DOE_STATE_DIR="$tmp/state"
export ORCA_CLI="$t/fake-orca.sh" FAKE_BOTS="$tmp/live-bots"; : >"$FAKE_BOTS"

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

# ---- Repo bots on the server: appeared since the last apply, still missing, re-offer interval ----
rm -rf "$DOE_STATE_DIR"; git -C "$DOE_REPO_DIR" remote set-url origin "$tmp/origin.git"
defbot() { mkdir -p "$tmp/dev/orca/bots/$1"; printf '{ "name": "%s", "agent": "claude", "skills": [] }\n' "$2" >"$tmp/dev/orca/bots/$1/definition.json"
  git -C "$tmp/dev" add -A; git -C "$tmp/dev" commit -qm "bot $1"; git -C "$tmp/dev" push -q origin main; git -C "$tmp/dev" rev-parse HEAD; }
printf '%s\n' "Old Bot" "Not In Repo" >"$FAKE_BOTS"
oc >/dev/null 2>&1
[[ "$(cat "$DOE_STATE_DIR/known-bots")" == $'Not In Repo\nOld Bot' ]] && ok "no known-bots file: the check records the server's bots as the baseline" || bad "baseline: $(cat "$DOE_STATE_DIR/known-bots" 2>&1)"

defbot old "Old Bot" >/dev/null; c3="$(defbot alpha "Alpha Bot")"
git -C "$DOE_REPO_DIR" pull -q --ff-only; oc --record >/dev/null
out="$(oc 2>&1)"; rc=$?
[[ $rc == 0 && "$out" == *"still missing"*"Alpha Bot"* && "$out" != *"Old Bot"* && "$out" != *"moved"* ]] \
  && ok "a repo bot missing from the server wakes the model to offer it" || bad "missing rc=$rc out=$out"
out="$(oc 2>&1)"; rc=$?; [[ $rc == 0 ]] && ok "it keeps asking until the offer is recorded" || bad "missing not re-asked rc=$rc"

export DOE_NOW=1000000
out="$(oc --offered "Alpha Bot")"; [[ "$(cat "$DOE_STATE_DIR/offered-bots")" == $'1000000\tAlpha Bot' ]] && ok "--offered records the time of the card" || bad "offered: $out"
out="$(oc 2>&1)"; rc=$?; [[ $rc == 1 && -z "$out" ]] && ok "after an offer, the 10-minute checks stay quiet" || bad "after offer rc=$rc out=$out"
out="$(DOE_NOW=$((1000000 + 23 * 3600)) oc 2>&1)"; rc=$?; [[ $rc == 1 ]] && ok "still quiet 23h later" || bad "23h rc=$rc out=$out"
out="$(DOE_NOW=$((1000000 + 24 * 3600)) oc 2>&1)"; rc=$?; [[ $rc == 0 && "$out" == *"Alpha Bot"* ]] && ok "24h after the offer it asks again" || bad "24h rc=$rc out=$out"
out="$(DOE_NOW=$((1000000 + 2 * 3600)) DOE_REOFFER_HOURS=1 oc 2>&1)"; rc=$?; [[ $rc == 0 ]] && ok "DOE_REOFFER_HOURS sets the interval" || bad "reoffer hours rc=$rc"
oc --offered "Alpha Bot" "Beta Bot" >/dev/null; DOE_NOW=1000500 oc --offered "Alpha Bot" >/dev/null
[[ "$(grep -c 'Alpha Bot' "$DOE_STATE_DIR/offered-bots")" == 1 && "$(grep 'Alpha Bot' "$DOE_STATE_DIR/offered-bots")" == $'1000500\tAlpha Bot' ]] \
  && ok "--offered keeps one line per bot, the latest" || bad "offered dedupe: $(cat "$DOE_STATE_DIR/offered-bots")"

echo "Alpha Bot" >>"$FAKE_BOTS"
out="$(oc 2>&1)"; rc=$?
[[ $rc == 0 && "$out" == *"created on this server"*"Alpha Bot"* && "$out" != *"still missing"* ]] \
  && ok "a repo bot created since the last apply wakes the model to apply" || bad "appeared rc=$rc out=$out"
! grep -q "Alpha Bot" "$DOE_STATE_DIR/offered-bots" && ok "a bot that now exists drops out of offered-bots" || bad "offered not pruned"
out="$(oc 2>&1)"; rc=$?; [[ $rc == 0 ]] && ok "it keeps asking until the run records the apply" || bad "appeared not re-asked rc=$rc"
oc --record "$c3" >/dev/null
out="$(oc 2>&1)"; rc=$?; [[ $rc == 1 && -z "$out" ]] && grep -Fxq "Alpha Bot" "$DOE_STATE_DIR/known-bots" \
  && ok "--record marks the server's bots as known; then nothing to do" || bad "after record rc=$rc out=$out"

grep -v "Alpha Bot" "$FAKE_BOTS" >"$tmp/b" && mv "$tmp/b" "$FAKE_BOTS"
out="$(oc 2>&1)"; rc=$?; [[ $rc == 0 && "$out" == *"still missing"*"Alpha Bot"* ]] && ! grep -q "Alpha Bot" "$DOE_STATE_DIR/known-bots" \
  && ok "a deleted repo bot is missing again and is forgotten as known" || bad "deleted rc=$rc out=$out"
oc --offered "Alpha Bot" >/dev/null; echo "Alpha Bot" >>"$FAKE_BOTS"
out="$(oc 2>&1)"; rc=$?; [[ $rc == 0 && "$out" == *"created on this server"*"Alpha Bot"* ]] && ok "created again, it counts as new" || bad "recreated rc=$rc out=$out"
oc --record "$c3" >/dev/null

echo "Not Defined" >>"$FAKE_BOTS"
out="$(oc 2>&1)"; rc=$?; [[ $rc == 1 ]] && ok "a new bot that is not in orca/bots/ is not our business" || bad "non-repo bot rc=$rc out=$out"

commit orca/skills/x/SKILL.md >/dev/null; defbot gamma "Gamma Bot" >/dev/null
out="$(oc 2>&1)"; rc=$?
[[ $rc == 0 && "$out" == *"orca/skills/x/SKILL.md"* && "$out" == *"still missing"*"Gamma Bot"* ]] && ok "an orca/ change and a missing bot are both reported" || bad "both rc=$rc out=$out"

out="$(FAKE_ORCA_FAIL=1 oc 2>&1)"; rc=$?; [[ $rc == 2 && "$out" == *"bot list"* ]] && ok "a failed orca bot list is an error (run skipped)" || bad "orca fail rc=$rc out=$out"
last_before="$(oc --last)"; out="$(FAKE_ORCA_FAIL=1 oc --record "$c3" 2>&1)"; rc=$?
[[ $rc == 2 && "$(oc --last)" == "$last_before" ]] && ok "--record records nothing when orca bot list fails" || bad "record orca fail rc=$rc"
out="$(oc --offered 2>&1)"; rc=$?; [[ $rc == 2 ]] && ok "--offered needs a name" || bad "offered no name rc=$rc"
unset DOE_NOW

[[ $fail == 0 ]] && echo "all director-of-engineering tests passed"
exit $fail
