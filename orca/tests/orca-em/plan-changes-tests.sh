#!/usr/bin/env bash
# Offline tests for the Orca EM's plan-changes.sh, the precheck of the plan-merged breakdown automation (ENG-60).
# No GitHub or Orca calls: "origin" is a local bare repo in a temp folder. Run by run-tests.sh.
#   bash orca/tests/orca-em/plan-changes-tests.sh
set -uo pipefail
t="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; script="$t/../../bots/orca-em/bin/plan-changes.sh"
auto="$t/../../automations/plan-merged-ticket-breakdown.json"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export PLANS_REPO_DIR="$tmp/checkout" ALERTS_EM_STATE_DIR="$tmp/state"

git init -q --bare -b main "$tmp/origin.git"
git clone -q "$tmp/origin.git" "$tmp/dev" 2>/dev/null
push() { git -C "$tmp/dev" add -A; git -C "$tmp/dev" commit -qm "$1"; git -C "$tmp/dev" push -q origin main; git -C "$tmp/dev" rev-parse HEAD; }
commit() { mkdir -p "$tmp/dev/$(dirname "$1")"; echo "$RANDOM" >>"$tmp/dev/$1"; push "$1"; }
first="$(commit README.md)"
git clone -q "$tmp/origin.git" "$PLANS_REPO_DIR"
pc() { bash "$script" "$@"; }

out="$(pc 2>&1)"; rc=$?
[[ $rc == 1 && -z "$out" && "$(pc --last)" == "$first" ]] && ok "plans: first run records origin/main and skips the model" || bad "plans first run rc=$rc out=$out"

out="$(pc 2>&1)"; rc=$?
[[ $rc == 1 && -z "$out" ]] && ok "plans: origin/main unchanged, nothing to do" || bad "plans unchanged rc=$rc out=$out"

c="$(commit services/x.ts)"; commit grokbot/plans/_template.md >/dev/null; commit grokbot/plans/sub/notes.md >/dev/null
c="$(commit grokbot/skills/ticket-breakdown.md)"
out="$(pc 2>&1)"; rc=$?
[[ $rc == 1 && -z "$out" && "$(pc --last)" == "$c" ]] && ok "plans: a merge with no plan (code, template, nested file, skill) is recorded and skips the model" || bad "plans non-plan rc=$rc out=$out last=$(pc --last)"

commit grokbot/plans/position-alerts.md >/dev/null; c2="$(commit docs/notes.md)"
out="$(pc 2>&1)"; rc=$?
[[ $rc == 0 && "$out" == *"grokbot/plans/position-alerts.md"* && "$out" != *docs/notes.md* && "$out" == *"--record $c2"* && "$(pc --last)" == "$c" ]] \
  && ok "plans: a merged plan wakes the EM, prints the commit to record and records nothing yet" || bad "plans merged rc=$rc out=$out last=$(pc --last)"
out="$(pc 2>&1)"; rc=$?
[[ $rc == 0 ]] && ok "plans: offered again until the run records it" || bad "plans not re-offered rc=$rc"

pc --record "$c2" >/dev/null
out="$(pc 2>&1)"; rc=$?
[[ $rc == 1 && -z "$out" ]] && ok "plans: after --record the same merge does not wake the EM again" || bad "plans after record rc=$rc out=$out"

git -C "$tmp/dev" rm -q grokbot/plans/position-alerts.md; push "rm plan" >/dev/null
out="$(pc 2>&1)"; rc=$?
[[ $rc == 1 && -z "$out" ]] && ok "plans: deleting a plan does not wake the EM" || bad "plans delete rc=$rc out=$out"

c3="$(commit grokbot/plans/harness.md)"
pc >/dev/null; out="$(pc --record)"; [[ "$(pc --last)" == "$c3" ]] && ok "plans: --record defaults to the origin/main the precheck fetched" || bad "plans record default: $out"
out="$(pc --record nope 2>&1)"; rc=$?; [[ $rc == 2 && "$(pc --last)" == "$c3" ]] && ok "plans: --record refuses a bad SHA and keeps the state" || bad "plans bad record rc=$rc"

echo deadbeefdeadbeefdeadbeefdeadbeefdeadbeef >"$ALERTS_EM_STATE_DIR/plans-last-sha"
out="$(pc 2>&1)"; rc=$?; [[ $rc == 2 && "$out" == *"not in"* ]] && ok "plans: an unknown last commit is an error (run skipped)" || bad "plans unknown sha rc=$rc out=$out"
out="$(PLANS_REPO_DIR="$tmp/none" pc 2>&1)"; rc=$?; [[ $rc == 2 ]] && ok "plans: no checkout is an error" || bad "plans no checkout rc=$rc"

# The automation that runs this precheck.
[[ "$(jq -r '.bot, .trigger, .precheck.command, (.on|length)' "$auto" | paste -sd'|' -)" == 'orca-em|*/10 * * * *|cd {{botDir}} && bash bin/plan-changes.sh|0' ]] \
  && ok "plans: automation is an orca-em 10-minute schedule gated by plan-changes.sh" || bad "plans automation shape"
p="$(jq -r .prompt "$auto")"
missing=""
for want in ticket-breakdown Backlog "plan-changes.sh --record" "record nothing" "Do not dispatch"; do
  [[ "$p" == *"$want"* ]] || missing+=" [$want]"
done
[[ -z "$missing" ]] && ok "plans: automation prompt names ticket-breakdown, Backlog, record-after-success and no dispatch" || bad "plans automation prompt lacks:$missing"

exit $fail
