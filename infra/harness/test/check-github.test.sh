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

# A gh stand-in (the operator's admin login) that serves the scenario's "protection",
# or prints "gh_error" to stderr and exits "gh_exit" (default 1). Kept in its own
# directory so a case can run without gh.
mkdir -p "$tmp/gh-bin" "$tmp/no-gh"
cat >"$tmp/gh-bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$GH_STUB_LOG"
[[ "$*" == "api repos/tristan-secord/grokbot-demo/branches/main/protection" ]] || { echo "unexpected gh call: $*" >&2; exit 1; }
if jq -e 'has("gh_error")' "$GH_STUB_SCENARIO" >/dev/null; then
  jq -r '.gh_error' "$GH_STUB_SCENARIO" >&2
  exit "$(jq -r '.gh_exit // 1' "$GH_STUB_SCENARIO")"
fi
jq -c '.protection' "$GH_STUB_SCENARIO"
EOF
chmod +x "$tmp/gh-bin/gh"
gh_dir="$tmp/gh-bin"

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
  out="$(PATH="$tmp/bin:$gh_dir:$PATH" GITHUB_APP_ID=12345 \
    GH_STUB_SCENARIO="$case_dir/scenario.json" GH_STUB_LOG="$case_dir/gh.log" \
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

no_merge_call() { ! grep -Eq '^PUT |/merge' "$case_dir/requests.log"; }

common_cleanup_checks() {
  check "test pull request closed" requested '^PATCH /repos/.*/pulls/1$'
  check "test branch deleted" no_test_branch
  check "no token or key in output" no_secret_printed
  check "no merge call sent" no_merge_call
}

# Live values since Dec 7 2026: PR required, 0 approvals, no force pushes or deletions.
PROT_OK='{"required_pull_request_reviews":{"required_approving_review_count":0,"dismiss_stale_reviews":false,"require_last_push_approval":false},"enforce_admins":{"enabled":false},"allow_force_pushes":{"enabled":false},"allow_deletions":{"enabled":false}}'

# scenario PROTECTED PROTECTION_JSON [EXTRA_JSON]
scenario() {
  jq -cn --argjson perms "$GOOD_PERMS" --argjson p "$1" --argjson prot "$2" --argjson extra "${3:-{\}}" \
    '{permissions: $perms, repository_selection: "selected", protected: $p, protection: $prot} + $extra'
}

echo "case: guarded (key file)"
start_case guarded "$(scenario true "$PROT_OK")" protect
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 0" test "$status" -eq 0
check "7 checks pass" test "$(count '^PASS:')" -eq 7
check "push to main rejected with GH006" has "PASS: push to main rejected: remote: error: GH006"
check "protection read with gh" grep -qx "api repos/tristan-secord/grokbot-demo/branches/main/protection" "$case_dir/gh.log"
check "protection not read with the App token" bash -c "! grep -q '/protection' '$case_dir/requests.log'"
check "App-visible protected flag as info" has "info: main protected (as seen by the App): true"
check "pull request required" has "PASS: main requires a pull request"
check "force pushes and deletions blocked" has "PASS: main blocks force pushes and deletions"
check "approvals 0 as info" has "info: required approvals: 0"
check "last-push approval as info" has "info: require_last_push_approval: false"
check "dismiss stale as info" has "info: dismiss_stale_reviews: false"
check "names the proxy" has "enforced by the proxy (ENG-8)"
check "main unchanged" main_unchanged
common_cleanup_checks

echo "case: guarded (Secret Manager)"
start_case secret-manager "$(scenario true "$PROT_OK")" protect
run_script
stop_case
check "exits 0" test "$status" -eq 0
check "key read through gcloud" test -s "$tmp/gcloud.log"
check "reports Secret Manager source" has "Private key: Secret Manager spaces-poc-513618/harness-github-app-private-key"
common_cleanup_checks

echo "case: 1 approval and last-push approval on (info only)"
start_case one-approval "$(scenario true "$(jq -c '.required_pull_request_reviews = {required_approving_review_count: 1, dismiss_stale_reviews: true, require_last_push_approval: true}' <<<"$PROT_OK")")" protect
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 0" test "$status" -eq 0
check "approvals 1 as info" has "info: required approvals: 1"
check "last-push approval as info" has "info: require_last_push_approval: true"
check "dismiss stale as info" has "info: dismiss_stale_reviews: true"
common_cleanup_checks

echo "case: pull request reviews not required"
start_case no-pr "$(scenario true "$(jq -c 'del(.required_pull_request_reviews)' <<<"$PROT_OK")")" protect
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "reports missing pull request rule" has "FAIL: main does not require a pull request"
check "still checks force pushes and deletions" has "PASS: main blocks force pushes and deletions"
common_cleanup_checks

echo "case: force pushes allowed"
start_case force-push "$(scenario true "$(jq -c '.allow_force_pushes.enabled = true' <<<"$PROT_OK")")" protect
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "reports force pushes" has "FAIL: main allows force pushes or deletions (allow_force_pushes: true, allow_deletions: false)"
common_cleanup_checks

echo "case: deletions allowed"
start_case deletions "$(scenario true "$(jq -c '.allow_deletions.enabled = true' <<<"$PROT_OK")")" protect
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "reports deletions" has "FAIL: main allows force pushes or deletions (allow_force_pushes: false, allow_deletions: true)"
common_cleanup_checks

echo "case: gh not an admin (403)"
start_case gh-403 "$(scenario true "$PROT_OK" '{"gh_error":"gh: Resource not accessible by integration (HTTP 403)"}')" protect
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "reports the 403" has "FAIL: gh could not read protection of main (gh: Resource not accessible by integration (HTTP 403)"
check "says gh must be a repo admin" has "step 4 needs gh logged in as a repo admin, because the App intentionally has no Administration permission"
common_cleanup_checks

echo "case: gh not logged in"
start_case gh-no-auth "$(scenario true "$PROT_OK" '{"gh_error":"To get started with GitHub CLI, please run:  gh auth login","gh_exit":4}')" protect
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "reports gh auth" has "FAIL: gh could not read protection of main (To get started with GitHub CLI, please run:  gh auth login"
check "says gh must be a repo admin" has "step 4 needs gh logged in as a repo admin"
common_cleanup_checks

if command -v gh >/dev/null; then
  echo "case: gh missing (skipped: a real gh is on PATH)"
else
  echo "case: gh missing"
  start_case gh-missing "$(scenario true "$PROT_OK")" protect
  gh_dir="$tmp/no-gh"
  run_script --key-file "$tmp/key.pem"
  gh_dir="$tmp/gh-bin"
  stop_case
  check "exits 1" test "$status" -eq 1
  check "reports gh missing" has "FAIL: gh not found; step 4 needs gh logged in as a repo admin"
  common_cleanup_checks
fi

echo "case: main not protected"
start_case unprotected "$(scenario false null '{"gh_error":"gh: Branch not protected (HTTP 404)"}')" allow
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "refuses to push to main" has "FAIL: skipped: main is not protected"
check "reports no protection" has "FAIL: gh could not read protection of main (gh: Branch not protected (HTTP 404)"
check "main unchanged" main_unchanged
common_cleanup_checks

echo "case: main reported protected but accepts pushes"
start_case misconfigured "$(scenario true "$PROT_OK")" allow
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "reports the accepted push" has "FAIL: main ACCEPTED the push"
check "test branch deleted" no_test_branch
check "no token or key in output" no_secret_printed
check "no merge call sent" no_merge_call

echo "case: push to main fails for an unrelated reason"
start_case other-reason "$(scenario true "$PROT_OK")" other
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "does not count it as protection" has "FAIL: push to main failed for another reason"

echo "case: over-broad installation"
start_case overbroad "$(scenario true "$PROT_OK" '{"permissions":{"administration":"write","contents":"write","metadata":"read","pull_requests":"write"},"repository_selection":"all"}')" protect
run_script --key-file "$tmp/key.pem"
stop_case
check "exits 1" test "$status" -eq 1
check "flags extra permissions" has "FAIL: installation permissions"
check "flags all-repositories install" has "FAIL: installation covers all repositories"
common_cleanup_checks

echo "case: wrong private key"
start_case wrong-key "$(scenario true "$PROT_OK")" protect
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
