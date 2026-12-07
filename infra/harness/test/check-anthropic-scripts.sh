#!/usr/bin/env bash
# Offline tests for scripts/add-anthropic-key.sh and scripts/check-workspace.sh.
# Stubs gcloud and curl on PATH, then checks exit codes, that the key reaches the
# stubs on stdin only, and that the key never appears in any output or argv.
#
# Usage: infra/harness/test/check-anthropic-scripts.sh
# Requires: bash, jq.

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
scripts="$here/../scripts"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

KEY="sk-ant-test-0123456789abcdefSECRET"
export STUB_LOG="$work/argv.log" STUB_STDIN="$work/stdin.log" STUB_KEY="$KEY" STUB_VALID_KEY="$KEY"
mkdir -p "$work/bin"

cat >"$work/bin/gcloud" <<'EOF'
#!/usr/bin/env bash
printf 'gcloud %s\n' "$*" >>"$STUB_LOG"
case "$*" in
  "secrets versions add "*)
    cat >>"$STUB_STDIN"
    [[ "${STUB_GCLOUD_FAIL:-}" == 1 ]] && { echo "ERROR: (gcloud) NOT_FOUND" >&2; exit 1; }
    echo "projects/1/secrets/$4/versions/7" ;;
  "secrets versions access "*)
    if [[ "$*" == *harness-task-vm@* ]]; then
      echo "ERROR: (gcloud.secrets.versions.access) PERMISSION_DENIED: Permission 'secretmanager.versions.access' denied" >&2
      exit 1
    fi
    printf '%s' "$STUB_KEY" ;;
  *) echo "unexpected gcloud call" >&2; exit 99 ;;
esac
EOF

cat >"$work/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >>"$STUB_LOG"
headers="$(cat)"
out=""
while [[ $# -gt 0 ]]; do
  [[ "$1" == "-o" ]] && out="$2"
  shift
done
if grep -qx "x-api-key: $STUB_VALID_KEY" <<<"$headers" && grep -qx 'anthropic-version: 2023-06-01' <<<"$headers"; then
  echo '{"data":[{"id":"m"}]}' >"$out"; printf '200'
else
  echo '{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}' >"$out"; printf '401'
fi
EOF
chmod +x "$work/bin/gcloud" "$work/bin/curl"
export PATH="$work/bin:$PATH"

failures=0
check() { # description expected_exit actual_exit output_file
  local ok=1
  [[ "$2" == "$3" ]] || ok=0
  if grep -qF -- "$KEY" "$4" "$STUB_LOG"; then ok=0; fi
  if [[ "$ok" == 1 ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1 (exit $3, expected $2; or the key leaked into output/argv)"
    sed 's/^/     | /' "$4"
    failures=$((failures + 1))
  fi
}
run() { # outfile cmd...
  local out="$1"
  shift
  set +e
  "$@" >"$out" 2>&1
  local rc=$?
  set -e
  echo "$rc"
}
reset() { : >"$STUB_LOG"; : >"$STUB_STDIN"; }

reset
rc="$(printf '%s\n' "$KEY" | run "$work/o1" "$scripts/add-anthropic-key.sh" alice)"
check "add: key from stdin" 0 "$rc" "$work/o1"
[[ "$(cat "$STUB_STDIN")" == "$KEY" ]] || { echo "FAIL add: gcloud stdin is not exactly the key"; failures=$((failures + 1)); }
grep -q 'secrets versions add anthropic-key-alice --project spaces-poc-513618 --data-file=-' "$STUB_LOG" ||
  { echo "FAIL add: wrong gcloud call"; failures=$((failures + 1)); }

reset
printf '%s\r\n' "$KEY" >"$work/keyfile"
rc="$(run "$work/o2" "$scripts/add-anthropic-key.sh" alice "$work/keyfile" </dev/null)"
check "add: key from file (CRLF stripped)" 0 "$rc" "$work/o2"
[[ "$(cat "$STUB_STDIN")" == "$KEY" ]] || { echo "FAIL add: file key not passed exactly"; failures=$((failures + 1)); }

reset
rc="$(run "$work/o3" "$scripts/add-anthropic-key.sh" alice "$KEY" </dev/null)"
check "add: refuses a key as an argument, without echoing it" 2 "$rc" "$work/o3"
[[ ! -s "$STUB_LOG" ]] || { echo "FAIL add: gcloud was called with a key argument"; failures=$((failures + 1)); }

reset
rc="$(run "$work/o4" "$scripts/add-anthropic-key.sh" alice "/no/such/$KEY.txt" </dev/null)"
check "add: missing file error does not echo the path" 2 "$rc" "$work/o4"

reset
rc="$(printf '' | run "$work/o5" "$scripts/add-anthropic-key.sh" alice)"
check "add: empty input rejected" 2 "$rc" "$work/o5"

reset
rc="$(printf '%s\nsecond\n' "$KEY" | run "$work/o6" "$scripts/add-anthropic-key.sh" alice)"
check "add: multi-line input rejected" 2 "$rc" "$work/o6"

reset
rc="$(printf '%s' "$KEY" | run "$work/o7" "$scripts/add-anthropic-key.sh" 'Bad_Slug')"
check "add: bad slug rejected" 2 "$rc" "$work/o7"

reset
rc="$(printf '%s' "$KEY" | STUB_GCLOUD_FAIL=1 run "$work/o8" "$scripts/add-anthropic-key.sh" alice)"
check "add: gcloud failure is exit 1" 1 "$rc" "$work/o8"

reset
rc="$(run "$work/c1" "$scripts/check-workspace.sh" alice --as proxy)"
check "check: as proxy, test call passes" 0 "$rc" "$work/c1"
grep -q 'impersonate-service-account harness-proxy@spaces-poc-513618.iam.gserviceaccount.com' "$STUB_LOG" ||
  { echo "FAIL check: did not impersonate the proxy"; failures=$((failures + 1)); }
grep -q 'HTTP 200' "$work/c1" || { echo "FAIL check: no HTTP 200 line"; failures=$((failures + 1)); }

reset
rc="$(run "$work/c2" "$scripts/check-workspace.sh" alice --as task-vm)"
check "check: as task-vm, cannot read the secret" 3 "$rc" "$work/c2"
grep -q 'PERMISSION_DENIED' "$work/c2" || { echo "FAIL check: denial reason not shown"; failures=$((failures + 1)); }
! grep -q '^curl' "$STUB_LOG" || { echo "FAIL check: curl ran without a key"; failures=$((failures + 1)); }

reset
rc="$(STUB_KEY="sk-ant-revoked" run "$work/c3" "$scripts/check-workspace.sh" alice)"
check "check: rejected key is exit 1 with the API error" 1 "$rc" "$work/c3"
! grep -qF "sk-ant-revoked" "$work/c3" "$STUB_LOG" || { echo "FAIL check: rejected key leaked"; failures=$((failures + 1)); }
grep -q 'authentication_error' "$work/c3" || { echo "FAIL check: API error not shown"; failures=$((failures + 1)); }

reset
rc="$(run "$work/c4" "$scripts/check-workspace.sh" alice --as someone)"
check "check: bad --as is usage error" 2 "$rc" "$work/c4"

echo
if [[ "$failures" -gt 0 ]]; then
  echo "check-anthropic-scripts: $failures failure(s)"
  exit 1
fi
echo "check-anthropic-scripts: pass"
