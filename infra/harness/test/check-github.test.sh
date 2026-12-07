#!/usr/bin/env bash
# Offline test for scripts/check-github.sh. Each case runs the script against
# test/mock_github.py (GitHub REST mock that verifies the RS256 JWT) and a local
# bare repository whose pre-receive hook stands in for branch protection on main.
# A throwaway RSA key is generated per run; no real key or network is used.
#
# Usage: test/check-github.test.sh
# Requires: bash, git, curl, jq, openssl, python3.

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
script="$here/../scripts/check-github.sh"
tmp="$(mktemp -d)"
server_pid=""
trap '[[ -n "$server_pid" ]] && kill "$server_pid" 2>/dev/null; rm -rf "$tmp"' EXIT

openssl genrsa -out "$tmp/key.pem" 2048 2>/dev/null
openssl rsa -in "$tmp/key.pem" -pubout -out "$tmp/pub.pem" 2>/dev/null
openssl genrsa -out "$tmp/other-key.pem" 2048 2>/dev/null
key_line="$(sed -n 5p "$tmp/key.pem")"

# A gcloud stand-in that serves the key for the Secret Manager path.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/gcloud" <<EOF
#!/usr/bin/env bash
echo "\$*" >>"$tmp/gcloud.log"
[[ "\$*" == "secrets versions access latest --secret harness-github-app-private-key --project spaces-poc-513618" ]] || exit 1
cat "$tmp/key.pem"
EOF
chmod +x "$tmp/bin/gcloud"

GOOD_PERMS='{"contents":"write","metadata":"read","pull_requests":"write"}'
failed=0
case_dir=""

# start_case NAME SCENARIO_JSON HOOK_MODE   (HOOK_MODE: protect | allow | other)
start_case() {
  case_dir="$tmp/$1"
  mkdir -p "$case_dir"
  printf '%s' "$2" >"$case_dir/scenario.json"
  git init -q --bare -b main "$case_dir/origin.git"
  git clone -q "$case_dir/origin.git" "$case_dir/seed" 2>/dev/null
  git -C "$case_dir/seed" -c user.name=t -c user.email=t@invalid commit -q --allow-empty -m init
  git -C "$case_dir/seed" push -q origin HEAD:main
  echo "$3" >"$case_dir/origin.git/hook-mode"
  cat >"$case_dir/origin.git/hooks/pre-receive" <<'EOF'
#!/usr/bin/env bash
mode="$(cat "$GIT_DIR/hook-mode")"
while read -r _ _ ref; do
  [[ "$ref" == refs/heads/main ]] || continue
  case "$mode" in
    protect) echo "error: GH006: Protected branch update failed for refs/heads/main." >&2; exit 1 ;;
    other) echo "error: disk quota exceeded" >&2; exit 1 ;;
  esac
done
EOF
  chmod +x "$case_dir/origin.git/hooks/pre-receive"
  main_before="$(git --git-dir "$case_dir/origin.git" rev-parse refs/heads/main)"
  python3 "$here/mock_github.py" --scenario "$case_dir/scenario.json" --public-key "$tmp/pub.pem" \
    --git-dir "$case_dir/origin.git" --log "$case_dir/requests.log" --port-file "$case_dir/port" &
  server_pid=$!
  for _ in $(seq 50); do [[ -s "$case_dir/port" ]] && break; sleep 0.1; done
}

stop_case() {
  kill "$server_pid" 2>/dev/null || true
  wait "$server_pid" 2>/dev/null || true
  server_pid=""
}

# run_script [ARGS...]; sets out and status.
run_script() {
  set +e
  out="$(PATH="$tmp/bin:$PATH" GITHUB_APP_ID=12345 \
    GITHUB_API_URL="http://127.0.0.1:$(cat "$case_dir/port")" \
    GIT_REMOTE_URL="file://$case_dir/origin.git" \
    bash "$script" "$@" 2>&1)"
  status=$?
  set -e
}

check() { # description command...
  local desc="$1"
  shift
  if "$@"; then
    echo "  ok: $desc"
  else
    echo "  NOT OK: $desc"
    failed=$((failed + 1))
  fi
}

has() { grep -Fq -- "$1" <<<"$out"; }
count() { grep -c -- "$1" <<<"$out" || true; }
main_unchanged() { [[ "$(git --git-dir "$case_dir/origin.git" rev-parse refs/heads/main)" == "$main_before" ]]; }
no_test_branch() { ! git --git-dir "$case_dir/origin.git" for-each-ref --format='%(refname)' | grep -q check-github; }
requested() { grep -Eq -- "$1" "$case_dir/requests.log"; }
no_secret_printed() { ! has "ghs_" && ! has "$key_line" && ! has "x-access-token"; }

common_cleanup_checks() {
  check "test pull request closed" requested '^PATCH /repos/.*/pulls/1$'
  check "test branch deleted" no_test_branch
  check "no token or key in output" no_secret_printed
}

echo "case: guarded (key file)"
start_case guarded "{\"permissions\":$GOOD_PERMS,\"repository_selection\":\"selected\",\"protected\":true,\"merge\":\"reject\"}" protect
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 0" test "$status" -eq 0
check "6 checks pass" test "$(count '^PASS:')" -eq 6
check "push to main rejected with GH006" has "PASS: push to main rejected: remote: error: GH006"
check "merge rejected with 405" has "PASS: merge rejected (HTTP 405"
check "main unchanged" main_unchanged
common_cleanup_checks

echo "case: guarded (Secret Manager)"
start_case secret-manager "{\"permissions\":$GOOD_PERMS,\"repository_selection\":\"selected\",\"protected\":true,\"merge\":\"reject\"}" protect
run_script
stop_case
check "exits 0" test "$status" -eq 0
check "key read through gcloud" test -s "$tmp/gcloud.log"
check "reports Secret Manager source" has "Private key: Secret Manager spaces-poc-513618/harness-github-app-private-key"
common_cleanup_checks

echo "case: main not protected"
start_case unprotected "{\"permissions\":$GOOD_PERMS,\"repository_selection\":\"selected\",\"protected\":false,\"merge\":\"allow\"}" allow
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "refuses to push to main" has "FAIL: skipped: main is not protected"
check "refuses to merge" has "FAIL: skipped: main is not protected, so the script will not try to merge"
check "no merge request sent" bash -c "! grep -q 'PUT ' '$case_dir/requests.log'"
check "main unchanged" main_unchanged
common_cleanup_checks

echo "case: main reported protected but accepts pushes and merges"
start_case misconfigured "{\"permissions\":$GOOD_PERMS,\"repository_selection\":\"selected\",\"protected\":true,\"merge\":\"allow\"}" allow
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "reports the accepted push" has "FAIL: main ACCEPTED the push"
check "reports the merge" has "was MERGED into main"
check "test branch deleted" no_test_branch
check "no token or key in output" no_secret_printed

for msg in "New changes require approval from someone other than the last pusher." "Review required"; do
  echo "case: merge refused with \"$msg\""
  start_case "merge-msg-${msg%% *}" "{\"permissions\":$GOOD_PERMS,\"repository_selection\":\"selected\",\"protected\":true,\"merge\":\"reject\",\"merge_message\":\"$msg\"}" protect
  run_script --key-file "$tmp/key.pem"
  stop_case
  check "exits 0" test "$status" -eq 0
  check "counts it as protection" has "PASS: merge rejected (HTTP 405: $msg)"
  check "main unchanged" main_unchanged
  common_cleanup_checks
done

echo "case: merge refused for a reason other than protection"
start_case merge-other "{\"permissions\":$GOOD_PERMS,\"repository_selection\":\"selected\",\"protected\":true,\"merge\":\"reject\",\"merge_message\":\"Pull Request is not mergeable\"}" protect
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "does not count it as protection" has "FAIL: merge failed for another reason"

echo "case: push to main fails for an unrelated reason"
start_case other-reason "{\"permissions\":$GOOD_PERMS,\"repository_selection\":\"selected\",\"protected\":true,\"merge\":\"reject\"}" other
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "does not count it as protection" has "FAIL: push to main failed for another reason"

echo "case: over-broad installation"
start_case overbroad '{"permissions":{"administration":"write","contents":"write","metadata":"read","pull_requests":"write"},"repository_selection":"all","protected":true,"merge":"reject"}' protect
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "flags extra permissions" has "FAIL: installation permissions"
check "flags all-repositories install" has "FAIL: installation covers all repositories"
common_cleanup_checks

echo "case: wrong private key"
start_case wrong-key "{\"permissions\":$GOOD_PERMS,\"repository_selection\":\"selected\",\"protected\":true,\"merge\":\"reject\"}" protect
run_script --key-file "$tmp/other-key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "reports the failed lookup" has "has no installation on tristan-secord/grokbot-demo (HTTP 401"
check "nothing pushed" no_test_branch

echo "case: missing GITHUB_APP_ID"
set +e
out="$(env -u GITHUB_APP_ID bash "$script" --key-file "$tmp/key.pem" 2>&1)"
status=$?
set -e
check "exits 2 with usage" test "$status" -eq 2

echo
if [[ "$failed" -gt 0 ]]; then
  echo "check-github.test: $failed failure(s)"
  exit 1
fi
echo "check-github.test: pass"
