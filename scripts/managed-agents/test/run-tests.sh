#!/usr/bin/env bash
# Offline tests for watchdog.sh and stop-all-agents.sh.
# A fake curl (test/fake-curl/curl) comes first on PATH. It serves test/fixtures/ and logs every call.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scripts=$(cd "$here/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

export PATH="$here/fake-curl:$PATH"
export FAKE_CURL_FIXTURES="$here/fixtures"
export MA_API_BASE="https://fake.invalid/v1"
export MA_API_KEY="test-key-not-real"
unset ANTHROPIC_API_KEY

pass=0
fail=0
ok() { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1"; fail=$((fail + 1)); }
check() {
  local name="$1"
  shift
  if "$@"; then ok "$name"; else bad "$name"; fi
}

# run NAME SCRIPT ARGS...: runs with a fresh call log. Sets rc, out (stdout+stderr) and log.
run() {
  local name="$1"
  shift
  log="$work/$name.log"
  out="$work/$name.out"
  : >"$log"
  export FAKE_CURL_LOG="$log"
  rc=0
  "$@" >"$out" 2>&1 || rc=$?
}

not() { ! "$@"; }
calls() { jq -c "select($1)" "$log"; }
count() { calls "$1" | wc -l | tr -d ' '; }
none() { [[ "$(count "$1")" -eq 0 ]]; }
one() { [[ "$(count "$1")" -eq 1 ]]; }
interrupt_of() { echo ".method == \"POST\" and .path == \"/sessions/$1/events\" and (.body | fromjson | .events[0].type) == \"user.interrupt\""; }
archive_of() { echo ".method == \"POST\" and .path == \"/sessions/$1/archive\""; }
writes_to() { echo "(.method != \"GET\") and (.path | startswith(\"/sessions/$1\"))"; }
all_outputs=()
collect() { all_outputs+=("$out" "$log"); }
count_is() { [[ "$(count "$2")" -eq "$1" ]]; }
not_in() { ! grep -Eq "$2" "$1"; }
interrupt_before_archive() {
  local i a
  i=$(grep -n "\"POST\".*\"/sessions/$1/events\"" "$log" | head -1 | cut -d: -f1)
  a=$(grep -n "\"/sessions/$1/archive\"" "$log" | head -1 | cut -d: -f1)
  [[ -n "$i" && -n "$a" && "$i" -lt "$a" ]]
}
json_len() { [[ "$(jq length "$out")" -eq "$1" ]]; }
all_auth_ok() { [[ -s "$log" ]] && none '.auth != "ok"'; }
logs_all() { [[ -n "$(cat "$work"/*.log | jq -c "select($1)")" ]]; }

# 1. Watchdog dry run.
run dry "$scripts/watchdog.sh"
collect
check "watchdog dry run exits 2 when a session is over a cap" test "$rc" -eq 2
check "watchdog dry run makes no POST or DELETE" none '.method != "GET"'
check "watchdog dry run follows next_page" one '.path == "/sessions" and .query.page == "page_2"'
check "watchdog dry run reports over time" grep -q 'sesn_old.*would-stop (over time)' "$out"
check "watchdog dry run reports over turns" grep -q 'sesn_chatty.*turns=31.*would-stop (over turns)' "$out"
check "watchdog dry run reports the pending ask" grep -q 'sesn_ask.*would-deny 1' "$out"
check "watchdog skips archived and terminated sessions" not_in "$out" 'sesn_(archived|done)'

# 2. Watchdog --enforce.
run enforce "$scripts/watchdog.sh" --enforce
collect
check "watchdog --enforce exits 2" test "$rc" -eq 2
check "over-time session is interrupted" one "$(interrupt_of sesn_old)"
check "over-time session is archived" one "$(archive_of sesn_old)"
check "over-turns session is interrupted" one "$(interrupt_of sesn_chatty)"
check "over-turns session is archived" one "$(archive_of sesn_chatty)"
check "interrupt comes before archive" interrupt_before_archive sesn_old
check "healthy session is left alone" none "$(writes_to sesn_ok)"
check "pending ask gets exactly one deny" one '.method == "POST" and .path == "/sessions/sesn_ask/events"
  and (.body | fromjson | .events == [{"type":"user.tool_confirmation","tool_use_id":"tu_pending","result":"deny"}])'
check "pending-ask session is not stopped" none "$(archive_of sesn_ask)"
check "no confirmation is ever allow" none '.body != "" and (.body | fromjson | [.events[]? | select(.result == "allow")] | length) > 0'
check "archived and terminated sessions get no writes" none '.method != "GET" and (.path | test("sesn_(archived|done)"))'

# 3. Watchdog with higher caps and --json.
run json "$scripts/watchdog.sh" --json --max-minutes 1000 --max-turns 1000
collect
check "watchdog under caps exits 0" test "$rc" -eq 0
check "watchdog --json prints a JSON array of live sessions" json_len 4

# 4. stop-all without --yes.
run stop_dry "$scripts/stop-all-agents.sh"
collect
check "stop-all without --yes exits 1" test "$rc" -eq 1
check "stop-all without --yes makes no POST or DELETE" none '.method != "GET"'
check "stop-all without --yes lists what it would stop" grep -q 'Would interrupt and archive 5 session' "$out"

# 5. stop-all --yes.
run stop_yes "$scripts/stop-all-agents.sh" --yes
collect
check "stop-all --yes exits 0" test "$rc" -eq 0
for id in sesn_old sesn_chatty sesn_ok sesn_ask; do
  check "stop-all interrupts $id" one "$(interrupt_of "$id")"
done
for id in sesn_old sesn_chatty sesn_ok sesn_ask sesn_done; do
  check "stop-all archives $id" one "$(archive_of "$id")"
done
check "stop-all leaves the archived session alone" none "$(writes_to sesn_archived)"
check "stop-all does not delete without --delete" none '.method == "DELETE"'
check "stop-all prints the summary" grep -q 'Sessions: 5. Interrupted: 4. Archived: 5. Deleted: 0. Failed: 0.' "$out"

# 6. stop-all --yes --delete.
run stop_delete "$scripts/stop-all-agents.sh" --yes --delete
collect
check "stop-all --delete exits 0" test "$rc" -eq 0
check "stop-all --delete deletes each archived session" count_is 5 '.method == "DELETE"'

# 7. No key.
run nokey env -u MA_API_KEY "$scripts/watchdog.sh"
check "watchdog without a key exits 1" test "$rc" -eq 1
check "watchdog without a key makes no call" test ! -s "$log"
run nokey_stop env -u MA_API_KEY "$scripts/stop-all-agents.sh" --yes
check "stop-all without a key exits 1" test "$rc" -eq 1
check "stop-all without a key makes no call" test ! -s "$log"

# 8. ANTHROPIC_API_KEY fallback.
run fallback env -u MA_API_KEY ANTHROPIC_API_KEY="test-key-not-real" "$scripts/watchdog.sh"
collect
check "ANTHROPIC_API_KEY works as a fallback" all_auth_ok

# 9. The key.
check "every call sent the key in the x-api-key header" not logs_all '.auth != "ok"'
check "the key never appears on a curl command line" not logs_all '.key_in_argv'
check "the key never appears in any output or call log" not grep -q "$MA_API_KEY" "${all_outputs[@]}"

echo
echo "passed: $pass, failed: $fail"
[[ "$fail" -eq 0 ]]
