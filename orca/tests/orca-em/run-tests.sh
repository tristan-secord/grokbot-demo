#!/usr/bin/env bash
# Offline tests for the Orca EM's next-ticket.sh, handoff-brief.sh and ticket-dispatch skill.
# No Linear, GitHub or Orca calls: a fake `orca` answers from fixtures/, a fake `gh` from $FAKE_MERGED.
#   bash orca/tests/orca-em/run-tests.sh
# File install is tested by test/orca.test.ts (orca/scripts/apply.mjs).
set -uo pipefail
t="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; root="$t/../../bots/orca-em"; skills="$t/../../skills"
# Test the scripts' defaults: copy bin/ without the live next-ticket.conf, which would override the env.
root="$(mktemp -d)"; cp -p "$t/../../bots/orca-em/bin/next-ticket.sh" "$t/../../bots/orca-em/bin/handoff-brief.sh" "$root/" && mkdir "$root/bin" && mv "$root"/*.sh "$root/bin/"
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
nt --claim --all >/dev/null   # default cap: 3 in flight
out="$(MAX_IN_FLIGHT=0 nt --project "AI Agent Harness" --claim --all 2>&1)"; rc=$?; [[ $rc == 0 && "$(ids <<<"$out")" == "ENG-31" ]] && ok "MAX_IN_FLIGHT=0 means no cap (3 already in flight, still picks)" || bad "cap0: rc=$rc out=$out"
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
[[ "$brief" == *"This chat is the ticket's room until its pull request is merged or closed"* && "$brief" == *"come to this chat (its existing chat id), never to a new chat"* ]] && ok "handoff-brief says the chat stays open and follow-ups use its existing chat id" || bad "brief existing-chat rule missing"

# --- ENG-54: the PR-merged automation's own precheck command skips the run when there is nothing to do
pc="$(jq -r '.precheck.command' "$t/../../automations/github-pr-merged-in-grokbot-demo-precheck.json")"; pc="${pc//\{\{botDir\}\}/$root}"
pre() { bash -c "$pc"; }
rm -rf "$st"; st="$(mktemp -d)"; export ALERTS_EM_STATE_DIR="$st"
nt --claim --all >/dev/null   # ENG-35..37 in flight: the cap of 3 is full
export FAKE_MERGED="orca-poc/smaller-vm-schedule"   # a merge that is not a dispatched ticket
out="$(pre 2>/dev/null)"; rc=$?
[[ $rc == 1 && -z "$out" ]] && ok "merge with nothing to close out or hand over (cap full): precheck exits 1, no model run" || bad "nothing-to-do merge rc=$rc out=$out"
[[ "$(ls "$st" | paste -sd' ' -)" == "dispatched-ENG-35 dispatched-ENG-36 dispatched-ENG-37" ]] && ok "that precheck changes no claim" || bad "precheck changed state: $(ls "$st")"
export FAKE_MERGED="dev/eng-36"
out="$(pre 2>/dev/null)"; rc=$?
[[ $rc == 0 && "$out" == TIDY$'\t'ENG-36* ]] && ok "merge of a dispatched ticket's PR: precheck exits 0 (close it out)" || bad "close-out merge rc=$rc out=$out"
unset FAKE_MERGED
rm -rf "$st"; st="$(mktemp -d)"; export ALERTS_EM_STATE_DIR="$st"
out="$(READY_STATES=Nope pre 2>/dev/null)"; rc=$?
[[ $rc == 1 && -z "$out" ]] && ok "merge with free slots but no ready ticket: precheck exits 1, no model run" || bad "no-ready merge rc=$rc out=$out"
out="$(pre)"; rc=$?
[[ $rc == 0 && "$(ids <<<"$out")" == "ENG-35" ]] && ok "merge with a ready ticket and a free slot: precheck exits 0 (hand it over)" || bad "hand-over merge rc=$rc out=$out"
rm -rf "$st"; st="$(mktemp -d)"; export ALERTS_EM_STATE_DIR="$st"

out="$(ORCA_CLI=/bin/false nt 2>&1)"; rc=$?
[[ $rc == 2 ]] && ok "Linear failure exits 2 (automation skips)" || bad "error path rc=$rc"

# --- skills mention the exact handoff flags
grep -q -- "--to bot:developer --chat new --type handoff" "$skills/ticket-dispatch/SKILL.md" && ok "ticket-dispatch uses the handoff command" || bad "handoff command missing"
! grep -q "worker-start --item\|worker-start --worktree" "$skills/ticket-dispatch/SKILL.md" && ok "ticket-dispatch no longer starts workers" || bad "worker-start left in ticket-dispatch"
grep -q "existing Developer chat (id from \`orca bot chats --bot developer\`) with \`--chat <id>\`, never \`--chat new\`" "$skills/ticket-dispatch/SKILL.md" && grep -q "never \`--chat new\`" "$t/../../bots/orca-em/SOUL.md" && ok "EM skill and SOUL send ticket follow-ups to the existing chat id" || bad "existing chat id rule missing in EM"
grep -q "tidying never closes a chat" "$skills/ticket-dispatch/SKILL.md" && ok "tidy step does not close chats" || bad "tidy chat rule missing"

# --- ENG-50: same repo and worker access as the Developer; kept rules unchanged
em="$t/../../bots/orca-em"; dev="$t/../../bots/developer"
jq -e '(.permissions.deny | index("Bash(orca orchestration worker-start:*)")) == null' "$em/.claude/settings.json" >/dev/null && ok "EM settings allow worker-start" || bad "EM still denies worker-start"
# gh repo and gh api differ on purpose since ENG-73 (read-only gh for the EM); checked below.
diff <(jq -S '[.permissions.deny[] | select(test("^Bash\\((git clone|git worktree|git push|orca orchestration)"))] | sort' "$em/.claude/settings.json") \
     <(jq -S '[.permissions.deny[] | select(test("^Bash\\((git clone|git worktree|git push|orca orchestration)"))] | sort' "$dev/.claude/settings.json") >/dev/null \
  && ok "EM clone, push and worker permissions match the Developer's" || bad "EM clone/push/worker permissions differ from the Developer's"
# --- ENG-73: read-only gh moves from deny to allow; gh api keeps every write flag denied
jq -e '.permissions.deny | (index("Bash(gh api:*)") == null) and (index("Bash(gh repo:*)") == null)' "$em/.claude/settings.json" >/dev/null && ok "EM no longer denies all of gh api and gh repo" || bad "EM still denies gh api or gh repo outright"
jq -e '.permissions.allow as $a | ["gh pr view","gh pr list","gh pr checks","gh pr diff","gh issue view","gh issue list","gh run view","gh run list","gh label list","gh repo view"] | all(. as $c | $a | index("Bash(\($c):*)"))' "$em/.claude/settings.json" >/dev/null \
  && jq -e '.permissions.allow | index("Bash(gh api repos/tristan-secord/*)")' "$em/.claude/settings.json" >/dev/null && ok "EM allows the read-only gh commands" || bad "EM read-only gh allow list incomplete"
jq -e '.permissions.deny as $d | ["-X","--method","-f","-F","--field","--raw-field","--input","-iX","-if","-iF","-ii"] | all(. as $f | $d | index("Bash(gh api *\($f)*)"))' "$em/.claude/settings.json" >/dev/null && ok "EM denies gh api write flags" || bad "EM gh api write-flag denies missing"
jq -e '.permissions.deny as $d | ["gh pr merge","gh pr review","gh pr close","gh pr ready","gh secret","gh auth","git push","git clone","gh repo clone","gh repo create","gh repo delete","gh repo edit"] | all(. as $c | $d | index("Bash(\($c):*)"))' "$em/.claude/settings.json" >/dev/null && ok "EM still denies merge, review, close, ready, secret, auth, push, clone and repo writes" || bad "EM kept denies missing"
jq -e '.permissions.deny | index("Bash(gh pr merge:*)") and index("Bash(gh pr review:*)")' "$em/.claude/settings.json" >/dev/null && ok "EM settings still deny merge and review" || bad "EM merge/review deny missing"
! grep -q "never check out the repository in your home\|Never start Orca workers yourself" "$em/SOUL.md" && ok "EM SOUL no longer forbids checkout and workers" || bad "old EM never-rules left"
grep -q "Never check out the repository inside your home folder" "$em/SOUL.md" && grep -q "You may start Orca workers" "$em/SOUL.md" && ok "EM SOUL says where to check out and that it may start workers" || bad "EM SOUL checkout/worker wording missing"
grep -q "never run \`gh pr merge\`, never approve or request changes on a pull request, never change branch protection" "$em/SOUL.md" && grep -q "No cap on tickets in flight" "$em/SOUL.md" && grep -q "goes to the Developer bot by handoff" "$em/SOUL.md" && ok "EM SOUL keeps merge, review, branch protection, cap and handoff rules" || bad "kept EM rules changed"

rm -rf "$bin" "$st" "$root"
exit $fail
