#!/usr/bin/env bash
# Inside checks for scripts/check-image.sh. Runs as root on the test VM, piped in
# over IAP SSH ("sudo bash -s -- CLAUDE_VERSION NODE_MAJOR"); not baked into the
# image. Prints one PASS/FAIL line per check and exits 1 if any failed.

# Helper functions below run through check(), which shellcheck cannot follow.
# shellcheck disable=SC2317

set -uo pipefail

want_claude="$1"
want_node_major="$2"
settings=/etc/claude-code/managed-settings.json
kill_all=/opt/harness/bin/kill_all

failures=0
pass() { echo "PASS: $*"; }
fail() {
  echo "FAIL: $*"
  failures=$((failures + 1))
}
check() { # DESCRIPTION COMMAND...
  local desc="$1"
  shift
  if "$@" >/dev/null 2>&1; then pass "$desc"; else fail "$desc"; fi
}
owner_mode() { stat -c '%U:%G %a' "$1" 2>/dev/null; }
# shellcheck disable=SC2329 # called indirectly through check()
uu_not_installed() { [[ "$(dpkg-query -W -f='${Status}' unattended-upgrades 2>/dev/null)" != "install ok installed" ]]; }
# shellcheck disable=SC2329
not_active() { ! systemctl is-active --quiet "$1"; }
# shellcheck disable=SC2329
no_agent_processes() { ! pgrep -u agent; }
procs_in() { { wc -l <"$1/cgroup.procs"; } 2>/dev/null || echo 0; }

# Booted with UEFI Secure Boot on (SecureBoot efivar: 4 attribute bytes, then 1).
sb="$(od -An -t u1 -j4 -N1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | tr -d ' ')"
check "UEFI Secure Boot enabled in firmware (SecureBoot=$sb)" test "$sb" = 1

got_claude="$(runuser -u agent -- env HOME=/home/agent claude --version 2>/dev/null | awk '{ print $1 }')"
check "claude --version is $want_claude as agent (got '$got_claude')" test "$got_claude" = "$want_claude"
got_node="$(node -p 'process.versions.node' 2>/dev/null)"
check "node major is $want_node_major (got '$got_node')" test "${got_node%%.*}" = "$want_node_major"

check "$settings is root:root 644 (got '$(owner_mode "$settings")')" test "$(owner_mode "$settings")" = "root:root 644"
check "/etc/claude-code is root:root 755 (got '$(owner_mode /etc/claude-code)')" test "$(owner_mode /etc/claude-code)" = "root:root 755"
for kv in CLAUDE_CODE_ENABLE_TELEMETRY=0 DISABLE_TELEMETRY=1 DISABLE_ERROR_REPORTING=1 \
  CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1 DISABLE_UPDATES=1; do
  key="${kv%%=*}"
  val="${kv#*=}"
  check "managed settings env.$key is \"$val\"" \
    node -e 'const s = require(process.argv[1]); process.exit(s.env && s.env[process.argv[2]] === process.argv[3] ? 0 : 1)' \
    "$settings" "$key" "$val"
done

check "/opt/harness/bin is a root:root 755 directory" test -d /opt/harness/bin -a "$(owner_mode /opt/harness/bin)" = "root:root 755"
check "$kill_all is root:root 755 (got '$(owner_mode "$kill_all")')" test -x "$kill_all" -a "$(owner_mode "$kill_all")" = "root:root 755"

check "unattended-upgrades package not installed" uu_not_installed
check "unattended-upgrades.service not active" not_active unattended-upgrades.service
check "apt-daily-upgrade.timer not active" not_active apt-daily-upgrade.timer
check "apt-daily.timer not active" not_active apt-daily.timer

# kill_all: a task unit (the documented way) running as agent, with a background
# loop that ignores SIGTERM next to one that does not.
unit="harness-task-check-$$"
systemd-run --quiet --unit="$unit" --uid=agent --gid=agent --property=KillMode=control-group \
  /bin/bash -c '(trap "" TERM; while :; do sleep 0.2; done) & while :; do sleep 0.2; done'
cg="/sys/fs/cgroup$(systemctl show --property=ControlGroup --value "$unit.service")"
for _ in $(seq 1 50); do
  [[ "$(procs_in "$cg")" -ge 2 ]] && break
  sleep 0.1
done
before="$(procs_in "$cg")"
check "task unit $unit runs >= 2 agent processes (got $before)" test "$before" -ge 2
t0="$(date +%s%N)"
out="$("$kill_all" 2>&1)"
rc=$?
t1="$(date +%s%N)"
ms=$(((t1 - t0) / 1000000))
while IFS= read -r line; do echo "    | $line"; done <<<"$out"
check "kill_all exit 0 (got $rc)" test "$rc" -eq 0
left="$(procs_in "$cg")"
check "task cgroup empty after kill_all (got $left)" test "$left" -eq 0
check "no agent processes left" no_agent_processes
check "kill_all took $ms ms (< 5000)" test "$ms" -lt 5000
systemctl reset-failed "$unit.service" >/dev/null 2>&1 || true

exit $((failures > 0))
