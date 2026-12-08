#!/usr/bin/env bash
# Offline tests for worker-spec.sh, the skills' rules, and (as root) remote-install.sh's file step.
#   bash grokbot/orca/developer/test/run-tests.sh
#   sudo bash grokbot/orca/developer/test/run-tests.sh     # also the installer against a fake bot folder
set -uo pipefail
t="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; root="$t/.."
export ORCA_CLI="$t/fake-orca.sh" FAKE_FIXTURES="$t/fixtures"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }

spec="$(bash "$root/bin/worker-spec.sh" ENG-36)"; rc=$?
[[ $rc == 0 ]] && ok "worker-spec exits 0" || bad "worker-spec rc=$rc"
for needle in "dev/eng-36" "git push -u origin dev/eng-36" "gh pr create --repo tristan-secord/grokbot-demo --base main --head dev/eng-36" "Open questions / answers" "Test plan" "https://linear.app/x/issue/ENG-36" "worker_done" "orca orchestration ask" "Never push to \`main\`" "never run \`gh pr merge\`" "Do not comment on or change the Linear ticket" "Write down how X works."; do
  [[ "$spec" == *"$needle"* ]] && ok "spec has: $needle" || bad "spec lacks: $needle"
done
out="$(ORCA_CLI=/bin/false bash "$root/bin/worker-spec.sh" ENG-36 2>&1)"; rc=$?
[[ $rc == 2 ]] && ok "Linear failure exits 2" || bad "error rc=$rc"
out="$(bash "$root/bin/worker-spec.sh" ENG-99 2>&1)"; rc=$?
[[ $rc == 2 ]] && ok "unknown ticket exits 2" || bad "unknown ticket rc=$rc"

# Rules text
grep -q "orchestration reply --id <msg>" "$root/skills/ticket-work/SKILL.md" && ok "ticket-work replies to the handoff with orchestration reply" || bad "reply missing"
grep -q "worker-start --worktree new-child --repo grokbot-demo --agent claude" "$root/skills/ticket-work/SKILL.md" && ok "ticket-work starts a worker in a new worktree" || bad "worker-start missing"
grep -q "Never edit the Linear ticket" "$root/SOUL.md" && grep -q "Never run \`gh pr merge\`" "$root/SOUL.md" && grep -q "Never push to \`main\`" "$root/SOUL.md" && ok "SOUL has the hard rules" || bad "SOUL rules"
! grep -q "orca linear \(status\|comment\) \(set\|add\)" "$root/skills"/*/SKILL.md && ok "skills never write Linear" || bad "skill writes Linear"
jq -e '.permissions.deny | index("Bash(gh pr merge:*)") and index("Bash(git push:*)") and index("Bash(orca linear status:*)")' "$root/claude/settings.json" >/dev/null && ok "claude settings deny merge, push and Linear writes" || bad "settings"
jq -e . "$root/claude/settings.json" >/dev/null && ok "settings.json is valid JSON" || bad "settings json"

if [[ $EUID == 0 ]]; then
  fake="$(mktemp -d)"; mkdir -p "$fake/bots/d1"
  echo '{"name":"Developer"}' >"$fake/bots/d1/bot.json"; echo "seed soul" >"$fake/bots/d1/SOUL.md"; echo keep >"$fake/bots/d1/MEMORY.md"
  owner="${TEST_OWNER:-$(id -un)}"
  for pass in 1 2; do
    out="$(BOTS_ROOTS="$fake/bots" OWNER="$owner" SKIP_REPO=1 SKIP_LINEAR=1 bash "$root/remote-install.sh" "$root" 2>&1)"; rc=$?
    [[ $rc == 0 ]] && ok "installer pass $pass exits 0" || { bad "installer pass $pass rc=$rc"; echo "$out"; }
  done
  h="$fake/bots/d1"
  [[ -f "$h/skills/ticket-work/SKILL.md" && -f "$h/skills/ticket-questions/SKILL.md" && -x "$h/bin/worker-spec.sh" && -f "$h/.claude/settings.json" ]] && ok "installer copied skills, script, settings" || bad "installer files"
  cmp -s "$h/SOUL.md" "$root/SOUL.md" && [[ "$(cat "$h/SOUL.md.orig")" == "seed soul" ]] && ok "SOUL.md replaced, original kept once" || bad "soul"
  [[ "$(cat "$h/MEMORY.md")" == keep ]] && ok "MEMORY.md untouched" || bad "memory"
  out="$(BOTS_ROOTS="$fake/bots" BOT_NAME=Nope OWNER="$owner" SKIP_REPO=1 SKIP_LINEAR=1 bash "$root/remote-install.sh" "$root" 2>&1)"; rc=$?
  [[ $rc == 1 && "$out" == *"Create it in the Orca app first"* ]] && ok "installer refuses when the bot does not exist" || bad "missing bot rc=$rc"
  rm -rf "$fake"
fi
exit $fail
