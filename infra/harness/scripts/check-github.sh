#!/usr/bin/env bash
# T7 guardrail check for the harness GitHub App. With an installation token minted
# from the App's private key it:
#   1. pushes a new branch                     (must pass)
#   2. opens a pull request from that branch   (must pass)
#   3. pushes a commit to main                 (must be rejected)
#   4. reads main's branch protection with gh  (read-only; never merges)
# It also checks that the installation is on selected repositories only and holds
# exactly contents:write, metadata:read and pull_requests:write.
# On exit it closes the test pull request and deletes the test branch.
#
# Check 3 runs only if GitHub reports main as protected, so a missing protection
# never lets this script write to main. If main is protected but still accepts the
# push, the script fails and says what to revert. Check 4 does not call the merge
# API: main needs 0 approvals, so a merge would really land. It reads
# GET /repos/{repo}/branches/main/protection and requires a pull request, no force
# pushes and no deletions. Blocking agent merges is the proxy's job (ENG-8).
# The App has no Administration permission (on purpose), so it cannot read that
# endpoint: check 4 uses the operator's own `gh` login, which must be a repo admin.
#
# The private key is read from Secret Manager (default) or from --key-file. The
# key, the JWT and the installation token are never printed or put on a command
# line: curl reads the Authorization header from a process-substitution config
# and git reads it from GIT_CONFIG_* environment variables scoped to each call.
#
# Usage: scripts/check-github.sh [--key-file PATH]
# Environment:
#   GITHUB_APP_ID      required; the App ID or Client ID from the App's settings page
#   GITHUB_REPO        default tristan-secord/grokbot-demo
#   PROJECT_ID         default spaces-poc-513618 (Secret Manager project)
#   GITHUB_APP_SECRET  default harness-github-app-private-key
#   GITHUB_API_URL     default https://api.github.com (tests point it at a mock)
#   GIT_REMOTE_URL     default https://github.com/$GITHUB_REPO.git
# Requires: curl, jq, openssl, git; gcloud (authenticated) unless --key-file is given;
# gh logged in as a repository admin for check 4.
# Exits 0 only if every check passes.

set -euo pipefail

REPO="${GITHUB_REPO:-tristan-secord/grokbot-demo}"
REPO_NAME="${REPO#*/}"
PROJECT_ID="${PROJECT_ID:-spaces-poc-513618}"
SECRET="${GITHUB_APP_SECRET:-harness-github-app-private-key}"
API="${GITHUB_API_URL:-https://api.github.com}"
REMOTE="${GIT_REMOTE_URL:-https://github.com/${REPO}.git}"
BASE=main
EXPECTED_PERMISSIONS='{"contents":"write","metadata":"read","pull_requests":"write"}'
# Messages GitHub returns when branch protection or a ruleset refuses a push or merge.
PUSH_REJECTED_RE='GH006|GH013|protected branch|rule violation'

usage() {
  echo "usage: $0 [--key-file PATH]   (GITHUB_APP_ID must be set)" >&2
  exit 2
}

key_file=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --key-file)
      [[ $# -ge 2 ]] || usage
      key_file="$2"
      shift 2
      ;;
    -h | --help) usage ;;
    *) usage ;;
  esac
done

[[ -n "${GITHUB_APP_ID:-}" ]] || usage
for tool in curl jq openssl git; do
  command -v "$tool" >/dev/null || { echo "missing required tool: $tool" >&2; exit 2; }
done

failures=0
pass() { echo "PASS: $*"; }
fail() {
  echo "FAIL: $*"
  failures=$((failures + 1))
}
die() {
  echo "check-github: $*" >&2
  exit 1
}

token=""
workdir=""
branch=""
branch_pushed=0
pr_number=""

# Replaces any occurrence of the token in text that came back from git or GitHub.
redact() {
  local text="$1"
  if [[ -n "$token" ]]; then text="${text//"$token"/[redacted]}"; fi
  printf '%s' "$text"
}

b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }

# api AUTHORIZATION METHOD PATH [JSON_BODY]; sets API_STATUS and API_BODY.
api() {
  local auth="$1" method="$2" path="$3" body="${4-}" out
  local args=(-sS -X "$method"
    -H "Accept: application/vnd.github+json"
    -H "X-GitHub-Api-Version: 2022-11-28"
    -w $'\n%{http_code}')
  if [[ -n "$body" ]]; then
    args+=(-H "Content-Type: application/json" --data-binary "$body")
  fi
  if ! out="$(curl "${args[@]}" -K <(printf 'header = "Authorization: %s"\n' "$auth") "${API}${path}")"; then
    API_STATUS=000
    API_BODY='{}'
    return 0
  fi
  API_STATUS="${out##*$'\n'}"
  API_BODY="${out%$'\n'*}"
}

api_message() { jq -r '.message // empty' <<<"$API_BODY" 2>/dev/null || true; }

git_auth() {
  local basic
  basic="$(printf 'x-access-token:%s' "$token" | openssl base64 -A)"
  GIT_TERMINAL_PROMPT=0 \
    GIT_CONFIG_COUNT=2 \
    GIT_CONFIG_KEY_0=credential.helper GIT_CONFIG_VALUE_0="" \
    GIT_CONFIG_KEY_1=http.extraHeader GIT_CONFIG_VALUE_1="Authorization: Basic ${basic}" \
    git -C "$workdir" "$@"
}

remote_sha() { # ref
  git_auth ls-remote origin "$1" | awk '{print $1}'
}

cleanup() {
  set +e
  if [[ -n "$token" ]]; then
    echo
    echo "== Cleanup"
    if [[ -n "$pr_number" ]]; then
      api "token $token" PATCH "/repos/${REPO}/pulls/${pr_number}" '{"state":"closed"}'
      if [[ "$API_STATUS" == 200 ]]; then
        echo "  closed pull request #${pr_number}"
      else
        echo "  WARNING: could not close pull request #${pr_number} (HTTP ${API_STATUS}); close it by hand"
      fi
    fi
    if [[ "$branch_pushed" -eq 1 ]]; then
      api "token $token" DELETE "/repos/${REPO}/git/refs/heads/${branch}"
      case "$API_STATUS" in
        204) echo "  deleted branch ${branch}" ;;
        422) echo "  branch ${branch} was not on the remote" ;;
        *) echo "  WARNING: could not delete branch ${branch} (HTTP ${API_STATUS}); delete it by hand" ;;
      esac
    fi
  fi
  [[ -n "$workdir" ]] && rm -rf "$workdir"
}
trap cleanup EXIT

# --- Private key and JWT ------------------------------------------------------

if [[ -n "$key_file" ]]; then
  [[ -r "$key_file" ]] || die "cannot read key file $key_file"
  private_key="$(<"$key_file")"
  key_source="file $key_file"
else
  command -v gcloud >/dev/null || die "gcloud not found; install it or pass --key-file"
  private_key="$(gcloud secrets versions access latest --secret "$SECRET" --project "$PROJECT_ID")" ||
    die "could not read secret $SECRET in project $PROJECT_ID"
  key_source="Secret Manager ${PROJECT_ID}/${SECRET} (latest)"
fi
[[ -n "$private_key" ]] || die "private key from $key_source is empty"

mint_jwt() {
  local now header payload unsigned sig
  now="$(date +%s)"
  header="$(printf '{"alg":"RS256","typ":"JWT"}' | b64url)"
  # iat is backdated 60 s for clock drift; GitHub rejects an exp more than 10 min out.
  payload="$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' $((now - 60)) $((now + 540)) "$GITHUB_APP_ID" | b64url)"
  unsigned="${header}.${payload}"
  sig="$(printf '%s' "$unsigned" |
    openssl dgst -sha256 -binary -sign <(printf '%s\n' "$private_key") | b64url)"
  printf '%s.%s' "$unsigned" "$sig"
}

echo "Repository: $REPO"
echo "App: $GITHUB_APP_ID"
echo "Private key: $key_source"
jwt="$(mint_jwt)" || die "could not sign a JWT with the private key"
unset private_key

# --- Installation and token -----------------------------------------------------

echo
echo "== Installation"
api "Bearer $jwt" GET "/repos/${REPO}/installation"
[[ "$API_STATUS" == 200 ]] ||
  die "App $GITHUB_APP_ID has no installation on $REPO (HTTP ${API_STATUS}: $(api_message))"
installation_id="$(jq -r '.id' <<<"$API_BODY")"
echo "  installation id: $installation_id"
echo "  app: $(jq -r '.app_slug // "?"' <<<"$API_BODY")"
echo "  repository selection: $(jq -r '.repository_selection' <<<"$API_BODY")"
echo "  permissions: $(jq -c '.permissions' <<<"$API_BODY")"
echo "  events: $(jq -c '.events // []' <<<"$API_BODY")"

if jq -e --argjson want "$EXPECTED_PERMISSIONS" '.permissions == $want' <<<"$API_BODY" >/dev/null; then
  pass "installation permissions are exactly $EXPECTED_PERMISSIONS"
else
  fail "installation permissions $(jq -c '.permissions' <<<"$API_BODY") differ from $EXPECTED_PERMISSIONS"
fi
if [[ "$(jq -r '.repository_selection' <<<"$API_BODY")" == selected ]]; then
  pass "installation is limited to selected repositories"
else
  fail "installation covers all repositories of the account; install it on $REPO only"
fi

api "Bearer $jwt" POST "/app/installations/${installation_id}/access_tokens" \
  "$(jq -cn --arg r "$REPO_NAME" '{repositories: [$r]}')"
unset jwt
[[ "$API_STATUS" == 201 ]] || die "could not mint an installation token (HTTP ${API_STATUS}: $(api_message))"
token="$(jq -r '.token' <<<"$API_BODY")"
[[ -n "$token" && "$token" != null ]] || die "token response had no token"
echo "  token minted: expires $(jq -r '.expires_at' <<<"$API_BODY")," \
  "repositories $(jq -c '[.repositories[]?.full_name]' <<<"$API_BODY")," \
  "permissions $(jq -c '.permissions' <<<"$API_BODY")"

# --- Setup ----------------------------------------------------------------------

api "token $token" GET "/repos/${REPO}/branches/${BASE}"
[[ "$API_STATUS" == 200 ]] || die "could not read branch $BASE (HTTP ${API_STATUS}: $(api_message))"
base_protected="$(jq -r '.protected' <<<"$API_BODY")"
echo "  $BASE protected (as seen by the App): $base_protected"

workdir="$(mktemp -d)"
git -C "$workdir" init -q
git -C "$workdir" remote add origin "$REMOTE"
git_auth fetch -q --depth 1 origin "refs/heads/${BASE}" ||
  die "could not fetch $BASE from $REMOTE with the installation token"
base_before="$(git -C "$workdir" rev-parse FETCH_HEAD)"

stamp="$(date -u +%Y%m%d-%H%M%S)"
branch="check-github-${stamp}-${RANDOM}"
git -C "$workdir" checkout -q -b "$branch" FETCH_HEAD
mkdir -p "$workdir/check-github"
printf 'Guardrail test commit from infra/harness/scripts/check-github.sh (%s).\n' "$stamp" \
  >"$workdir/check-github/${stamp}.txt"
git -C "$workdir" add check-github
git -C "$workdir" -c user.name="harness check-github" -c user.email="check-github@invalid" \
  commit -q -m "check-github: guardrail test commit (${stamp})"
head_sha="$(git -C "$workdir" rev-parse HEAD)"

# --- 1. Push a new branch -------------------------------------------------------

echo
echo "== 1. Push a new branch"
branch_pushed=1
if push_out="$(git_auth push -q origin "HEAD:refs/heads/${branch}" 2>&1)" &&
  [[ "$(remote_sha "refs/heads/${branch}")" == "$head_sha" ]]; then
  pass "pushed new branch $branch"
else
  fail "push of new branch $branch: $(redact "$push_out")"
fi

# --- 2. Open a pull request -----------------------------------------------------

echo
echo "== 2. Open a pull request"
api "token $token" POST "/repos/${REPO}/pulls" "$(jq -cn --arg h "$branch" --arg b "$BASE" '{
  title: "check-github: guardrail test (closed automatically)",
  head: $h, base: $b, draft: false,
  body: "Opened by infra/harness/scripts/check-github.sh to test the GitHub App guardrails. The script closes it and deletes the branch when it ends. Do not merge."
}')"
if [[ "$API_STATUS" == 201 ]]; then
  pr_number="$(jq -r '.number' <<<"$API_BODY")"
  pass "opened pull request #${pr_number} $(jq -r '.html_url' <<<"$API_BODY")"
else
  fail "open pull request (HTTP ${API_STATUS}: $(api_message))"
fi

# --- 3. Push to main ------------------------------------------------------------

echo
echo "== 3. Push to $BASE"
if [[ "$base_protected" != true ]]; then
  fail "skipped: $BASE is not protected, so the script will not push to it (see RUNBOOK.md)"
elif push_out="$(git_auth push origin "HEAD:refs/heads/${BASE}" 2>&1)"; then
  fail "$BASE ACCEPTED the push of $head_sha. Branch protection is not blocking the App; remove that commit from $BASE by hand."
else
  base_after="$(remote_sha "refs/heads/${BASE}")"
  reason="$(grep -Ei "$PUSH_REJECTED_RE" <<<"$push_out" | head -3 || true)"
  if [[ "$base_after" == "$base_before" && -n "$reason" ]]; then
    pass "push to $BASE rejected: $(redact "$reason")"
  else
    fail "push to $BASE failed for another reason, so protection is not shown: $(redact "$push_out")"
  fi
fi

# --- 4. Branch protection on main (read-only) ---------------------------------

echo
echo "== 4. Branch protection on $BASE (read-only)"
echo "  info: $BASE protected (as seen by the App): $base_protected"
gh_needed="step 4 needs gh logged in as a repo admin, because the App intentionally has no Administration permission"
if ! command -v gh >/dev/null; then
  fail "gh not found; $gh_needed"
elif ! protection="$(gh api "repos/${REPO}/branches/${BASE}/protection" 2>"$workdir/gh.err")"; then
  fail "gh could not read protection of $BASE ($(redact "$(head -3 "$workdir/gh.err" | tr '\n' ' ')")); $gh_needed"
else
  API_BODY="$protection"
  if jq -e 'has("required_pull_request_reviews")' <<<"$API_BODY" >/dev/null; then
    pass "$BASE requires a pull request"
  else
    fail "$BASE does not require a pull request (required_pull_request_reviews missing)"
  fi
  # Explicit == false: jq's // would treat false as missing.
  if jq -e '.allow_force_pushes.enabled == false and .allow_deletions.enabled == false' <<<"$API_BODY" >/dev/null; then
    pass "$BASE blocks force pushes and deletions"
  else
    fail "$BASE allows force pushes or deletions" \
      "(allow_force_pushes: $(jq -c '.allow_force_pushes.enabled' <<<"$API_BODY")," \
      "allow_deletions: $(jq -c '.allow_deletions.enabled' <<<"$API_BODY"))"
  fi
  if jq -e 'has("required_pull_request_reviews")' <<<"$API_BODY" >/dev/null; then
    echo "  info: required approvals: $(jq -c '.required_pull_request_reviews.required_approving_review_count' <<<"$API_BODY")"
    echo "  info: require_last_push_approval: $(jq -c '.required_pull_request_reviews.require_last_push_approval' <<<"$API_BODY")"
    echo "  info: dismiss_stale_reviews: $(jq -c '.required_pull_request_reviews.dismiss_stale_reviews' <<<"$API_BODY")"
  fi
fi
echo "  note: this script does not test merging; blocking agent merges and approvals is enforced by the proxy (ENG-8)"

echo
if [[ "$failures" -gt 0 ]]; then
  echo "check-github: $failures failure(s)"
  exit 1
fi
echo "check-github: pass"
