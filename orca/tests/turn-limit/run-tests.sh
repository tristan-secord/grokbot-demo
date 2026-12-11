#!/usr/bin/env bash
# Offline tests for orca/scripts/turn-limit.sh (ENG-61), with a fake orca and a fake gh.
#   bash orca/tests/turn-limit/run-tests.sh
set -uo pipefail
t="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; script="$t/../../scripts/turn-limit.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export ORCA_CLI="$t/fake-orca.sh" GH_CLI="$t/fake-gh.sh" FAKE_FIXTURES="$t/fixtures" FAKE_LOG="$tmp/log" FAKE_PRS="dev/eng-2"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }

jq -e '.maxTurns == 30' "$t/../../config/turn-limit.json" >/dev/null && ok "config sets maxTurns = 30" || bad "config maxTurns"

: >"$FAKE_LOG"
out="$(bash "$script" --dry-run)"; rc=$?
[[ $rc == 0 ]] && ok "dry run exits 0" || bad "dry run rc=$rc"
[[ ! -s "$FAKE_LOG" ]] && ok "dry run changes nothing" || bad "dry run wrote: $(cat "$FAKE_LOG")"
want=$'ENG-1\t31\tc1\tnew\nENG-4\t5+\tc4\t11\nENG-8\t31\tc8\t13'
[[ "$out" == "$want" ]] && ok "dry run lists ENG-1, ENG-4 (history cut off) and ENG-8" || bad "dry run output: $out"

: >"$FAKE_LOG"
out="$(bash "$script")"; rc=$?
[[ $rc == 0 ]] && ok "run exits 0" || bad "run rc=$rc"
log="$(cat "$FAKE_LOG")"
[[ "$out" == $'ENG-1\t31\tc1\t900\nENG-4\t5+\tc4\t11\nENG-8\t31\tc8\t13' ]] && ok "run prints the flagged chats" || bad "run output: $out"
grep -q "^item add --for bot:Developer --chat c1 --title ENG-1: turn limit passed without a PR" <<<"$log" && ok "adds an item for a chat with no open item" || bad "no item add for c1: $log"
grep -q "^item set 900 --status needs-you --note ENG-1: 31 turns in chat c1 and no pull request on dev/eng-1 (limit 30)." <<<"$log" && ok "sets the new item to Needs you" || bad "item 900 not set: $log"
grep -q "^item set 11 --status needs-you" <<<"$log" && ok "flags a cut-off history (item found by chat)" || bad "item 11 not set"
grep -q "^item set 13 --status needs-you" <<<"$log" && ok "finds the item by its ticket title" || bad "item 13 not set"
! grep -q "ENG-2\|c2" <<<"$log" && ok "a chat with a PR is not flagged" || bad "ENG-2 flagged"
! grep -q "ENG-3\|c3" <<<"$log" && ok "exactly maxTurns is not over the limit" || bad "ENG-3 flagged"
! grep -q "item set 12\|c5" <<<"$log" && ok "an item already at Needs you is not flagged again" || bad "ENG-5 flagged twice"
! grep -q "c6\|c7" <<<"$log" && ok "closed chats and chats without a ticket id are skipped" || bad "c6/c7 flagged"
[[ "$(grep -c . <<<"$log")" == 4 ]] && ok "four writes in total" || bad "writes: $log"

cfg="$tmp/c.json"; echo '{"maxTurns":40}' >"$cfg"
out="$(TURN_LIMIT_CONFIG="$cfg" bash "$script" --dry-run)"
[[ "$out" == $'ENG-4\t5+\tc4\t11' ]] && ok "N comes from the config file" || bad "config N ignored: $out"
for bad_cfg in '{}' '{"maxTurns":0}' '{"maxTurns":"x"}' 'not json'; do
  echo "$bad_cfg" >"$cfg"; TURN_LIMIT_CONFIG="$cfg" bash "$script" --dry-run >/dev/null 2>&1; rc=$?
  [[ $rc == 2 ]] && ok "bad config exits 2: $bad_cfg" || bad "bad config $bad_cfg rc=$rc"
done
TURN_LIMIT_CONFIG="$tmp/missing.json" bash "$script" --dry-run >/dev/null 2>&1; rc=$?
[[ $rc == 2 ]] && ok "missing config exits 2" || bad "missing config rc=$rc"
FAKE_GH_FAIL=1 bash "$script" --dry-run >/dev/null 2>&1; rc=$?
[[ $rc == 2 ]] && ok "GitHub failure exits 2" || bad "gh failure rc=$rc"
ORCA_CLI=/bin/false bash "$script" --dry-run >/dev/null 2>&1; rc=$?
[[ $rc == 2 ]] && ok "Orca failure exits 2" || bad "orca failure rc=$rc"
bash "$script" --nope >/dev/null 2>&1; rc=$?
[[ $rc == 2 ]] && ok "unknown argument exits 2" || bad "unknown arg rc=$rc"
! grep -qi "anthropic\|openai\|claude -p\|orca bot reply" "$script" && ok "checked by a script, no model call" || bad "script calls a model"

exit $fail
