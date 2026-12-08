#!/usr/bin/env bash
# Offline tests for next-ticket.sh, ticket-brief.sh and (as root) remote-install.sh's file step.
# No Linear, GitHub or Orca calls: a fake `orca` answers from test/fixtures.
#   bash grokbot/orca/alerts-em/test/run-tests.sh          # script tests
#   sudo bash grokbot/orca/alerts-em/test/run-tests.sh     # also the installer against a fake bot folder
set -uo pipefail
t="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; root="$t/.."
export ORCA_CLI="$t/fake-orca.sh" FAKE_FIXTURES="$t/fixtures"
export PATH="$t/nogh:$PATH"   # hide gh so the merged-PR check is skipped
mkdir -p "$t/nogh"; printf '#!/bin/sh\nexit 1\n' >"$t/nogh/gh"; chmod +x "$t/nogh/gh"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
st="$(mktemp -d)"; export ALERTS_EM_STATE_DIR="$st"

out="$(bash "$root/bin/next-ticket.sh")"; rc=$?
[[ $rc == 0 && "$out" == ENG-35$'\t'* ]] && ok "check picks ENG-35 (Service: alerts line, blocker done; skips assigned, harness, blocked, marked, backlog)" || bad "check: rc=$rc out=$out"
[[ -z "$(ls -A "$st")" ]] && ok "check-only writes nothing" || bad "check-only wrote state"

out="$(bash "$root/bin/next-ticket.sh" --claim)"; rc=$?
[[ $rc == 0 && -f "$st/dispatched-ENG-35" ]] && ok "--claim records ENG-35" || bad "claim rc=$rc"

out="$(bash "$root/bin/next-ticket.sh" 2>&1)"; rc=$?
[[ $rc == 1 && "$out" == *"in-flight cap reached (1/1)"* ]] && ok "cap of 1 in flight blocks the next pick" || bad "cap: rc=$rc out=$out"

out="$(MAX_IN_FLIGHT=2 bash "$root/bin/next-ticket.sh" 2>&1)"; rc=$?
[[ $rc == 1 ]] && ok "with cap 2 nothing else qualifies (ENG-35 claimed, no double pick)" || bad "cap2: rc=$rc out=$out"

out="$(bash "$root/bin/next-ticket.sh" --in-flight)"
[[ "$out" == "ENG-35 Todo"* ]] && ok "--in-flight lists ENG-35" || bad "in-flight: $out"

bash "$root/bin/next-ticket.sh" --release ENG-35 >/dev/null
[[ ! -e "$st/dispatched-ENG-35" ]] && ok "--release forgets the claim" || bad "release"

out="$(ALERTS_PROJECTS="AI Agent Harness" bash "$root/bin/next-ticket.sh")"
[[ "$out" == ENG-31$'\t'* ]] && ok "ALERTS_PROJECTS override changes the scope" || bad "override: $out"

brief="$(bash "$root/bin/ticket-brief.sh" ENG-35)"; rc=$?
[[ $rc == 0 && "$brief" == *"alerts-em/eng-35"* && "$brief" == *"worker_done"* && "$brief" == *"Never push to \`main\`"* ]] && ok "ticket-brief writes the worker brief" || bad "brief rc=$rc"

out="$(ORCA_CLI=/bin/false bash "$root/bin/next-ticket.sh" 2>&1)"; rc=$?
[[ $rc == 2 ]] && ok "Linear failure exits 2 (automation skips)" || bad "error path rc=$rc"
rm -rf "$st"

if [[ $EUID == 0 ]]; then
  fake="$(mktemp -d)"; mkdir -p "$fake/bots/x1"
  echo '{"name":"Alerts EM"}' >"$fake/bots/x1/bot.json"; echo "seed soul" >"$fake/bots/x1/SOUL.md"
  owner="${TEST_OWNER:-$(id -un)}"
  mkdir -p "$fake/bots/x1/.state"; touch "$fake/bots/x1/.state/dispatched-ENG-9"; echo keep >"$fake/bots/x1/MEMORY.md"
  for pass in 1 2; do
    out="$(BOTS_ROOTS="$fake/bots" OWNER="$owner" SKIP_REPO=1 SKIP_LINEAR=1 SKIP_AUTOMATION=1 bash "$root/remote-install.sh" "$root" 2>&1)"; rc=$?
    [[ $rc == 0 ]] && ok "installer pass $pass exits 0" || { bad "installer pass $pass rc=$rc"; echo "$out"; }
  done
  h="$fake/bots/x1"
  [[ -f "$h/skills/ticket-dispatch/SKILL.md" && -f "$h/skills/ticket-breakdown/SKILL.md" && -x "$h/bin/next-ticket.sh" && -x "$h/bin/ticket-brief.sh" && -f "$h/.claude/settings.json" ]] && ok "installer copied skills, scripts, settings" || bad "installer files"
  cmp -s "$h/SOUL.md" "$root/SOUL.md" && [[ "$(cat "$h/SOUL.md.orig")" == "seed soul" ]] && ok "SOUL.md replaced, original kept once" || bad "soul"
  [[ -e "$h/.state/dispatched-ENG-9" && "$(cat "$h/MEMORY.md")" == keep ]] && ok "claims and MEMORY.md untouched" || bad "state/memory"
  out="$(BOTS_ROOTS="$fake/bots" BOT_NAME=Nope OWNER="$owner" SKIP_REPO=1 SKIP_LINEAR=1 SKIP_AUTOMATION=1 bash "$root/remote-install.sh" "$root" 2>&1)"; rc=$?
  [[ $rc == 1 && "$out" == *"Create it in the Orca app first"* ]] && ok "installer refuses when the bot does not exist" || bad "missing bot rc=$rc"
  rm -rf "$fake"
fi
rm -rf "$t/nogh"
exit $fail
