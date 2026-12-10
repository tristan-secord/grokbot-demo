#!/usr/bin/env bash
# Offline tests for the Developer bot: worker-spec.sh and the rules in its SOUL, skills and settings.
#   bash orca/tests/developer/run-tests.sh
# File install is tested by test/orca.test.ts (orca/scripts/apply.mjs).
set -uo pipefail
t="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; root="$t/../../bots/developer"; skills="$t/../../skills"
export ORCA_CLI="$t/fake-orca.sh" FAKE_FIXTURES="$t/fixtures"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }

spec="$(bash "$root/bin/worker-spec.sh" ENG-36)"; rc=$?
[[ $rc == 0 ]] && ok "worker-spec exits 0" || bad "worker-spec rc=$rc"
for needle in "dev/eng-36" "git push -u origin dev/eng-36" "gh pr create --repo tristan-secord/grokbot-demo --base main --head dev/eng-36" "Open questions / answers" "Test plan" "https://linear.app/x/issue/ENG-36" "worker_done" "orca orchestration ask" "Never push to \`main\`" "never run \`gh pr merge\`" "Do not comment on or change the Linear ticket" "Write down how X works." "## Token saving" "more than about 50 lines" "mktemp" "tail -n 30" "no acknowledgement-only messages" "the ticket id, the link and the ask"; do
  [[ "$spec" == *"$needle"* ]] && ok "spec has: $needle" || bad "spec lacks: $needle"
done
out="$(ORCA_CLI=/bin/false bash "$root/bin/worker-spec.sh" ENG-36 2>&1)"; rc=$?
[[ $rc == 2 ]] && ok "Linear failure exits 2" || bad "error rc=$rc"
out="$(bash "$root/bin/worker-spec.sh" ENG-99 2>&1)"; rc=$?
[[ $rc == 2 ]] && ok "unknown ticket exits 2" || bad "unknown ticket rc=$rc"

# Rules text
grep -q "orchestration reply --id <msg>" "$skills/ticket-work/SKILL.md" && ok "ticket-work replies to the handoff with orchestration reply" || bad "reply missing"
grep -q "worker-start --worktree new-child --repo grokbot-demo --agent claude" "$skills/ticket-work/SKILL.md" && ok "ticket-work starts a worker in a new worktree" || bad "worker-start missing"
grep -q "Never edit the Linear ticket" "$root/SOUL.md" && grep -q "Never run \`gh pr merge\`" "$root/SOUL.md" && grep -q "Never push to \`main\`" "$root/SOUL.md" && ok "SOUL has the hard rules" || bad "SOUL rules"
! grep -q "orca linear \(status\|comment\) \(set\|add\)" "$skills"/{ticket-work,ticket-questions}/SKILL.md && ok "skills never write Linear" || bad "skill writes Linear"
grep -q "until the PR is merged or closed" "$skills/ticket-work/SKILL.md" && grep -q "never \`orca bot item done\` (with or without \`--force\`) while the PR is open" "$skills/ticket-work/SKILL.md" && grep -q "Never end, close or replace the ticket's chat while its pull request is open" "$root/SOUL.md" && ok "ticket chat stays open until the PR is merged or closed" || bad "chat-stays-open rule missing"
! grep -q "and finish\.$" "$skills/ticket-work/SKILL.md" && ok "ticket-work does not finish the chat when the PR opens" || bad "ticket-work still finishes on PR open"
jq -e '.permissions.deny | index("Bash(gh pr merge:*)") and index("Bash(git push:*)") and index("Bash(orca linear status:*)")' "$root/.claude/settings.json" >/dev/null && ok "claude settings deny merge, push and Linear writes" || bad "settings"
jq -e . "$root/.claude/settings.json" >/dev/null && ok "settings.json is valid JSON" || bad "settings json"

exit $fail
