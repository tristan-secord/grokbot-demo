#!/usr/bin/env bash
# Offline tests for next-ticket.sh, handoff-brief.sh and (as root) remote-install.sh's file step.
# No Linear, GitHub or Orca calls: a fake `orca` answers from test/fixtures, a fake `gh` from $FAKE_MERGED.
#   bash grokbot/orca/alerts-em/test/run-tests.sh          # script tests
#   sudo bash grokbot/orca/alerts-em/test/run-tests.sh     # also the installer against a fake bot folder
set -uo pipefail
t="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; root="$t/.."
export ORCA_CLI="$t/fake-orca.sh" FAKE_FIXTURES="$t/fixtures"
bin="$(mktemp -d)"; cp "$t/fake-gh.sh" "$bin/gh"; export PATH="$bin:$PATH"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
st="$(mktemp -d)"; export ALERTS_EM_STATE_DIR="$st"
nt() { bash "$root/bin/next-ticket.sh" "$@"; }
ids() { cut -f1 | paste -sd' ' -; }
ifl() { awk '{print $1}' | paste -sd' ' -; }

# --- selection (defaults: team ENG, projects "Position Alerts,Orca Demo", Todo, unassigned, cap 3)
out="$(nt)"; rc=$?
[[ $rc == 0 && "$(ids <<<"$out")" == "ENG-35" ]] && ok "check offers the first ticket only (ENG-35: Service: alerts line, blocker done)" || bad "check: rc=$rc out=$out"
[[ -z "$(ls -A "$st")" ]] && ok "check-only writes nothing" || bad "check-only wrote state"

out="$(nt --claim)"; rc=$?
[[ $rc == 0 && "$(ids <<<"$out")" == "ENG-35" && -f "$st/dispatched-ENG-35" ]] && ok "--claim takes one ticket and records it" || bad "claim rc=$rc out=$out"

out="$(nt --claim)"; [[ "$(ids <<<"$out")" == "ENG-36" ]] && ok "next run takes the next ticket (Orca Demo project is in scope by default)" || bad "second claim: $out"

out="$(nt --claim --all)"; [[ "$(ids <<<"$out")" == "ENG-37" ]] && ok "--all stops at the cap of 3 in flight (3rd slot only)" || bad "--all cap: $out"

out="$(nt 2>&1)"; rc=$?
[[ $rc == 1 && "$out" == *"in-flight cap reached (3/3)"* ]] && ok "cap of 3 blocks further picks" || bad "cap: rc=$rc out=$out"

out="$(nt --in-flight | ifl)"; [[ "$out" == "ENG-35 ENG-36 ENG-37" ]] && ok "--in-flight lists the three" || bad "in-flight: $out"

# --- merged PR frees the slot, is reported by --tidy, and the schedule precheck still passes
export FAKE_MERGED="dev/eng-36"
out="$(nt --tidy)"; [[ "$out" == "ENG-36"$'\t'"https://github.com/x/y/pull/7" ]] && ok "--tidy lists ENG-36 (PR merged, Linear not Done)" || bad "tidy: $out"
out="$(nt --in-flight | ifl)"; [[ "$out" == "ENG-35 ENG-37" ]] && ok "a merged PR is no longer in flight" || bad "in-flight after merge: $out"
out="$(nt --claim --all)"; [[ "$(ids <<<"$out")" == "" ]] && ok "ENG-39 stays blocked while ENG-37 is unfinished (free slot, nothing else ready)" || bad "blocked pick: $out"
nt >/dev/null; rc=$?; [[ $rc == 0 ]] && ok "precheck passes when only tidying is left" || bad "tidy precheck rc=$rc"
out="$(nt)"; [[ "$out" == TIDY$'\t'ENG-36* ]] && ok "check prints the TIDY line" || bad "tidy line: $out"
unset FAKE_MERGED

nt --release ENG-36 >/dev/null; [[ ! -e "$st/dispatched-ENG-36" ]] && ok "--release forgets a claim" || bad "release"

# --- scope and overrides
rm -rf "$st"; st="$(mktemp -d)"; export ALERTS_EM_STATE_DIR="$st"
out="$(MAX_IN_FLIGHT=1 nt --claim --all | ids)"; [[ "$out" == "ENG-35" ]] && ok "MAX_IN_FLIGHT=1 caps --all at one" || bad "cap1: $out"
out="$(MAX_IN_FLIGHT=1 nt 2>&1)"; rc=$?; [[ $rc == 1 ]] && ok "cap 1 reached after one claim" || bad "cap1 reached rc=$rc"
rm -rf "$st"; st="$(mktemp -d)"; export ALERTS_EM_STATE_DIR="$st"
out="$(ALERTS_PROJECTS="AI Agent Harness" nt | ids)"; [[ "$out" == "ENG-31" ]] && ok "ALERTS_PROJECTS override changes the scope" || bad "override: $out"
out="$(ALERTS_PROJECTS="Nope" nt --project "Orca Demo" --claim --all | ids)"; [[ "$out" == "ENG-35 ENG-36 ENG-37" ]] && ok "--project adds a project for one run (lead-EM mode)" || bad "--project: $out"
rm -rf "$st"; st="$(mktemp -d)"; export ALERTS_EM_STATE_DIR="$st"

# --- --only: owner-approved re-hand of one named ticket
rm -rf "$st"; st="$(mktemp -d)"; export ALERTS_EM_STATE_DIR="$st"
out="$(nt --only ENG-38 --claim | ids)"; [[ "$out" == "ENG-38" && -f "$st/dispatched-ENG-38" ]] && ok "--only re-hands a ticket that is In Progress (state and project rules waived)" || bad "--only: $out"
out="$(nt --only ENG-30 --claim 2>&1)"; rc=$?; [[ $rc == 1 && "$out" == *assigned* ]] && ok "--only still refuses an assigned ticket" || bad "--only assigned rc=$rc $out"
out="$(nt --only ENG-39 --claim 2>&1)"; rc=$?; [[ $rc == 1 && "$out" == *"blocked by ENG-37"* ]] && ok "--only still refuses a blocked ticket" || bad "--only blocked rc=$rc $out"
out="$(nt --only ENG-41 --claim 2>&1)"; rc=$?; [[ $rc == 1 && "$out" == *finished* ]] && ok "--only still refuses a finished ticket" || bad "--only finished rc=$rc $out"
rm -rf "$st"; st="$(mktemp -d)"; export ALERTS_EM_STATE_DIR="$st"

# --- handoff brief
brief="$(bash "$root/bin/handoff-brief.sh" ENG-36)"; rc=$?
[[ $rc == 0 && "$brief" == *"dev/eng-36"* && "$brief" == *"ticket-work"* && "$brief" == *"Never change the Linear ticket"* && "$brief" == *"Never merge"* ]] && ok "handoff-brief writes the Developer handoff" || bad "brief rc=$rc"
[[ "$brief" == *"Questions: send all open questions about this ticket to me in one message"* && "$brief" == *"--to \"bot:Orca EM\" --type question --subject 'ENG-36 questions'"* ]] && ok "handoff-brief tells the Developer to send questions to the EM" || bad "brief routing line missing"
[[ "$brief" != *"ask your owner"* ]] && ok "handoff-brief does not tell the Developer to ask the owner" || bad "brief still says ask your owner"

out="$(ORCA_CLI=/bin/false nt 2>&1)"; rc=$?
[[ $rc == 2 ]] && ok "Linear failure exits 2 (automation skips)" || bad "error path rc=$rc"

# --- skills mention the exact handoff flags
grep -q -- "--to bot:developer --chat new --type handoff" "$root/skills/ticket-dispatch/SKILL.md" && ok "ticket-dispatch uses the handoff command" || bad "handoff command missing"
! grep -q "worker-start --item\|worker-start --worktree" "$root/skills/ticket-dispatch/SKILL.md" && ok "ticket-dispatch no longer starts workers" || bad "worker-start left in ticket-dispatch"

if [[ $EUID == 0 ]]; then
  fake="$(mktemp -d)"; mkdir -p "$fake/bots/x1"
  echo '{"name":"Alerts EM"}' >"$fake/bots/x1/bot.json"; echo "seed soul" >"$fake/bots/x1/SOUL.md"
  owner="${TEST_OWNER:-$(id -un)}"
  mkdir -p "$fake/bots/x1/.state" "$fake/bots/x1/bin"; touch "$fake/bots/x1/.state/dispatched-ENG-9"; echo keep >"$fake/bots/x1/MEMORY.md"; touch "$fake/bots/x1/bin/ticket-brief.sh"
  for pass in 1 2; do
    out="$(BOTS_ROOTS="$fake/bots" OWNER="$owner" SKIP_DEVELOPER_CHECK=1 SKIP_LINEAR=1 SKIP_AUTOMATION=1 bash "$root/remote-install.sh" "$root" 2>&1)"; rc=$?
    [[ $rc == 0 ]] && ok "installer pass $pass exits 0" || { bad "installer pass $pass rc=$rc"; echo "$out"; }
  done
  h="$fake/bots/x1"
  [[ -f "$h/skills/ticket-dispatch/SKILL.md" && -f "$h/skills/project-lead/SKILL.md" && -f "$h/skills/ticket-breakdown/SKILL.md" && -x "$h/bin/next-ticket.sh" && -x "$h/bin/handoff-brief.sh" && -f "$h/.claude/settings.json" ]] && ok "installer copied skills, scripts, settings" || bad "installer files"
  [[ ! -e "$h/bin/ticket-brief.sh" ]] && ok "installer removes the old ticket-brief.sh" || bad "old brief left"
  grep -q 'ALERTS_PROJECTS=Position' "$h/bin/next-ticket.conf" && grep -q 'Orca' "$h/bin/next-ticket.conf" && grep -q 'MAX_IN_FLIGHT=3' "$h/bin/next-ticket.conf" && ok "first install writes default conf (Position Alerts,Orca Demo; cap 3)" || { bad "conf"; cat "$h/bin/next-ticket.conf"; }
  cmp -s "$h/SOUL.md" "$root/SOUL.md" && [[ "$(cat "$h/SOUL.md.orig")" == "seed soul" ]] && ok "SOUL.md replaced, original kept once" || bad "soul"
  [[ -e "$h/.state/dispatched-ENG-9" && "$(cat "$h/MEMORY.md")" == keep ]] && ok "claims and MEMORY.md untouched" || bad "state/memory"
  out="$(BOTS_ROOTS="$fake/bots" BOT_NAME=Nope OWNER="$owner" SKIP_DEVELOPER_CHECK=1 SKIP_LINEAR=1 SKIP_AUTOMATION=1 bash "$root/remote-install.sh" "$root" 2>&1)"; rc=$?
  [[ $rc == 1 && "$out" == *"Create it in the Orca app first"* ]] && ok "installer refuses when the bot does not exist" || bad "missing bot rc=$rc"
  rm -rf "$fake"
fi
rm -rf "$bin" "$st"
exit $fail
