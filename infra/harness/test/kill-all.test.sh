#!/usr/bin/env bash
# Offline test for image/files/opt/harness/bin/kill_all.
#
# Stub mode: systemctl is a stand-in and each task unit's cgroup is a fake
# directory whose cgroup.procs lists real background processes started here. This
# exercises kill_all's logic (SIGTERM, 2 s grace, SIGKILL, verify-empty, exit codes,
# output) with real processes, but not systemd or the kernel's cgroups;
# scripts/check-image.sh runs the same binary for real on a VM booted from the image.
#
# kill_all runs here as an unprivileged user, so that a process it is not allowed to
# signal can stand in for a survivor: as root, the test runs kill_all as "nobody"
# and the survivor is a root-owned sleep; as non-root, kill_all runs as you and the
# survivor is PID 1 (kill_all's signals to it fail with EPERM, harmlessly).
#
# Usage: test/kill-all.test.sh
# Requires: Linux (/proc), bash, util-linux setpriv (when run as root).

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
kill_all="$here/../image/files/opt/harness/bin/kill_all"
tmp="$(mktemp -d)"
chmod 755 "$tmp"
pids=()
cleanup() {
  local p
  for p in "${pids[@]}"; do kill -KILL "$p" 2>/dev/null || true; done
  rm -rf "$tmp"
}
trap cleanup EXIT

echo "mode: stub (fake systemctl and fake cgroup directories, real processes)"

if [[ "$(id -u)" -eq 0 ]]; then
  as_runner=(setpriv --reuid=nobody --regid=nogroup --clear-groups --)
else
  as_runner=()
fi

# systemctl stand-in. Units are lines "UNIT CONTROL_GROUP" in $tmp/units.
cat >"$tmp/systemctl" <<EOF
#!/usr/bin/env bash
echo "\$*" >>"$tmp/systemctl.log"
case "\$1" in
  list-units) awk '{ print \$1 " loaded active running harness task" }' "$tmp/units" ;;
  show) awk -v u="\${*: -1}" '\$1 == u { print \$2 }' "$tmp/units" ;;
  stop | reset-failed) ;;
  *) echo "unexpected systemctl call: \$*" >&2; exit 1 ;;
esac
EOF
chmod 755 "$tmp/systemctl"
: >"$tmp/systemctl.log"
chmod 666 "$tmp/systemctl.log"
cgroot="$tmp/cgroup"

failed=0
pass() { echo "PASS: $*"; }
fail() {
  echo "FAIL: $*"
  failed=$((failed + 1))
}
check() { # DESCRIPTION COMMAND...
  local desc="$1"
  shift
  if "$@"; then pass "$desc"; else fail "$desc"; fi
}

# new_unit ID: registers harness-task-ID.service with an empty fake cgroup.
new_unit() {
  local cg="/system.slice/harness-task-$1.service"
  mkdir -p "$cgroot$cg"
  : >"$cgroot$cg/cgroup.procs"
  echo "harness-task-$1.service $cg" >>"$tmp/units"
}

# start ID CMD...: starts CMD in the background as the runner and adds it to the unit's cgroup.
start() {
  local id="$1"
  shift
  "${as_runner[@]}" "$@" &
  pids+=("$!")
  disown "$!"
  echo "$!" >>"$cgroot/system.slice/harness-task-$id.service/cgroup.procs"
}

gone() { [[ ! -e "/proc/$1" ]] || [[ "$(awk '{ print $3 }' "/proc/$1/stat" 2>/dev/null)" == Z ]]; }

# run_kill_all ARGS...: sets rc, out and ms (elapsed milliseconds).
run_kill_all() {
  local t0 t1 line
  t0="$(date +%s%N)"
  set +e
  out="$("${as_runner[@]}" env HARNESS_CGROUP_ROOT="$cgroot" HARNESS_SYSTEMCTL="$tmp/systemctl" HARNESS_REQUIRE_ROOT=0 "$kill_all" "$@" 2>&1)"
  rc=$?
  set -e
  t1="$(date +%s%N)"
  ms=$(((t1 - t0) / 1000000))
  while IFS= read -r line; do echo "    | $line"; done <<<"$out"
}

reset() {
  rm -rf "$cgroot" "$tmp/units"
  mkdir -p "$cgroot"
  : >"$tmp/units"
}

loop='while :; do sleep 0.1; done'

echo "== no task units"
reset
run_kill_all
check "exit 0" test "$rc" -eq 0
check "reports nothing to stop" grep -qF "no task units found" <<<"$out"

echo "== invalid task id"
reset
run_kill_all 'x;rm'
check "exit 2" test "$rc" -eq 2

echo "== refuses to run as non-root by default"
set +e
out="$("${as_runner[@]}" env HARNESS_CGROUP_ROOT="$cgroot" HARNESS_SYSTEMCTL="$tmp/systemctl" "$kill_all" 2>&1)"
rc=$?
set -e
check "exit 2" test "$rc" -eq 2
check "says must run as root" grep -qF "must run as root" <<<"$out"

echo "== cooperative background loop (exits on SIGTERM)"
reset
new_unit coop
start coop bash -c "$loop"
start coop sleep 300
sleep 0.3
run_kill_all coop
check "exit 0" test "$rc" -eq 0
check "unit line" grep -qF "harness-task-coop.service: 2 process(es) found; all exited after SIGTERM" <<<"$out"
check "summary" grep -qF "stopped 2 process(es) (0 needed SIGKILL); 0 survived" <<<"$out"
check "took $ms ms, want < 2000" test "$ms" -lt 2000
for p in "${pids[@]: -2}"; do check "pid $p gone" gone "$p"; done
check "unit stopped via systemctl" grep -qF "stop --no-block harness-task-coop.service" "$tmp/systemctl.log"

echo "== loop ignoring SIGTERM (must be SIGKILLed), all units"
reset
new_unit stubborn
new_unit coop2
start stubborn bash -c "trap '' TERM; $loop"
start stubborn bash -c "trap '' TERM; exec sleep 300"
start coop2 bash -c "$loop"
sleep 0.3
run_kill_all
check "exit 0" test "$rc" -eq 0
check "SIGKILL line" grep -qF "harness-task-stubborn.service: 2 process(es) found; 2 still running after 2 s, SIGKILLed" <<<"$out"
check "second unit" grep -qF "harness-task-coop2.service: 1 process(es) found; all exited after SIGTERM" <<<"$out"
check "summary" grep -qF "units: 2; stopped 3 process(es) (2 needed SIGKILL); 0 survived" <<<"$out"
check "took $ms ms, want >= 2000 (grace) and < 5000" test "$ms" -ge 2000 -a "$ms" -lt 5000
for p in "${pids[@]: -3}"; do check "pid $p gone" gone "$p"; done

echo "== a process survives SIGKILL"
reset
new_unit stuck
start stuck bash -c "$loop"
if [[ "$(id -u)" -eq 0 ]]; then
  sleep 300 &
  survivor=$!
  pids+=("$survivor")
  disown "$survivor"
else
  survivor=1
fi
echo "$survivor" >>"$cgroot/system.slice/harness-task-stuck.service/cgroup.procs"
sleep 0.3
run_kill_all stuck
check "exit 1" test "$rc" -eq 1
check "names the survivor" grep -qF "1 SURVIVED SIGKILL: $survivor" <<<"$out"
check "summary" grep -qF "stopped 1 process(es) (1 needed SIGKILL); 1 survived" <<<"$out"
check "says FAILED" grep -qF "FAILED: processes survived" <<<"$out"
check "took $ms ms, want < 5000" test "$ms" -lt 5000

echo
if ((failed > 0)); then
  echo "kill-all.test.sh: $failed check(s) failed"
  exit 1
fi
echo "kill-all.test.sh: all checks passed"
