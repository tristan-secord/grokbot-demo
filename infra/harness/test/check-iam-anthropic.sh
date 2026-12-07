#!/usr/bin/env bash
# Offline tests for the per-developer Anthropic key rules in scripts/check-iam.sh.
# Stubs gcloud with fixture IAM policies and a fixture developers file, then checks
# that the compliant layout passes and each kind of violation fails.
#
# Usage: infra/harness/test/check-iam-anthropic.sh
# Requires: bash, jq.

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
script="$here/../scripts/check-iam.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

P=spaces-poc-513618
PROXY="serviceAccount:harness-proxy@$P.iam.gserviceaccount.com"
ACC=roles/secretmanager.secretAccessor
ADD=roles/secretmanager.secretVersionAdder
export STUB_DIR="$work/fx"
mkdir -p "$work/bin"

cat >"$work/bin/gcloud" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "iam service-accounts list "*) printf '%s\n' harness-proxy@spaces-poc-513618.iam.gserviceaccount.com harness-task-vm@spaces-poc-513618.iam.gserviceaccount.com ;;
  "secrets list "*) cat "$STUB_DIR/secrets.txt" ;;
  "projects get-iam-policy "*) cat "$STUB_DIR/project.json" ;;
  "secrets get-iam-policy "*) f="$STUB_DIR/policy-$3.json"; if [[ -f "$f" ]]; then cat "$f"; else echo '{}'; fi ;;
  *) echo "unexpected gcloud call: $*" >&2; exit 99 ;;
esac
EOF
chmod +x "$work/bin/gcloud"
export PATH="$work/bin:$PATH"

policy() { # "role member" pairs... -> IAM policy JSON
  printf '%s\n' "$@" | jq -R 'split(" ")' | jq -s 'group_by(.[0]) | {bindings: map({role: .[0][0], members: map(.[1])})}'
}

# Compliant layout: alice and bob, each with their own secret.
baseline() {
  rm -rf "$STUB_DIR"
  mkdir -p "$STUB_DIR"
  cat >"$STUB_DIR/developers.auto.tfvars" <<'EOF'
anthropic_key_people = {
  alice = "user:alice@example.com"
  bob   = "user:Bob@Example.com" # IAM may report a different case
  # carol = "user:carol@example.com"
}
EOF
  printf '%s\n' anthropic-key-alice anthropic-key-bob >"$STUB_DIR/secrets.txt"
  policy "roles/iam.securityReviewer user:owner@example.com" >"$STUB_DIR/project.json"
  policy "$ACC $PROXY" >"$STUB_DIR/policy-harness-github-app-private-key.json"
  policy "$ACC $PROXY" >"$STUB_DIR/policy-harness-linear-api-key.json"
  policy "$ACC $PROXY" "$ADD user:alice@example.com" >"$STUB_DIR/policy-anthropic-key-alice.json"
  policy "$ACC $PROXY" "$ADD user:bob@example.com" >"$STUB_DIR/policy-anthropic-key-bob.json"
}

failures=0
expect() { # description expected_exit expected_output_regex
  set +e
  DEVELOPERS_FILE="$STUB_DIR/developers.auto.tfvars" "$script" >"$work/out" 2>&1
  local rc=$?
  set -e
  if [[ "$rc" == "$2" ]] && grep -qE -- "$3" "$work/out"; then
    echo "ok   $1"
  else
    echo "FAIL $1 (exit $rc, expected $2 and /$3/)"
    sed 's/^/     | /' "$work/out"
    failures=$((failures + 1))
  fi
}

baseline
expect "compliant layout passes" 0 "check-iam: pass"

baseline
policy "$ACC $PROXY" "$ADD user:bob@example.com" "$ADD user:alice@example.com" >"$STUB_DIR/policy-anthropic-key-bob.json"
expect "developer with versionAdder on someone else's secret fails" 1 "developer alice .* holds $ADD on anthropic-key-bob"

baseline
policy "$ACC $PROXY" "$ACC user:alice@example.com" "$ADD user:alice@example.com" >"$STUB_DIR/policy-anthropic-key-alice.json"
expect "developer with accessor on their own secret fails" 1 "unexpected binding: $ACC user:alice@example.com"

baseline
policy "$ACC $PROXY" >"$STUB_DIR/policy-anthropic-key-bob.json"
expect "developer without versionAdder on their own secret fails" 1 "anthropic-key-bob is missing binding: $ADD user:bob@example.com"

baseline
policy "$ADD user:bob@example.com" >"$STUB_DIR/policy-anthropic-key-bob.json"
expect "proxy without accessor on a developer secret fails" 1 "proxy service account lacks $ACC on anthropic-key-bob"

baseline
echo anthropic-key-carol >>"$STUB_DIR/secrets.txt"
policy "$ACC $PROXY" >"$STUB_DIR/policy-anthropic-key-carol.json"
expect "secret not in developers file (commented entry) fails" 1 "anthropic-key-carol exists but carol is not in"

baseline
printf '%s\n' anthropic-key-alice >"$STUB_DIR/secrets.txt"
expect "listed developer without a secret fails" 1 "developer bob is listed but anthropic-key-bob does not exist"

baseline
sed -i 's#"user:alice@example.com"#"user:REPLACE-WITH-TRISTANS-GOOGLE-ACCOUNT"#' "$STUB_DIR/developers.auto.tfvars"
expect "placeholder account fails" 1 "developer alice has no Google account"

baseline
policy "$ADD user:alice@example.com" >"$STUB_DIR/project.json"
expect "developer with a project-wide Secret Manager role fails" 1 "developer alice .* holds $ADD project-wide"

baseline
policy "$ACC $PROXY" "$ADD user:bob@example.com" >"$STUB_DIR/policy-harness-linear-api-key.json"
expect "developer with a role on a fixed harness secret fails" 1 "developer bob .* holds $ADD on harness-linear-api-key"

echo
if [[ "$failures" -gt 0 ]]; then
  echo "check-iam-anthropic: $failures failure(s)"
  exit 1
fi
echo "check-iam-anthropic: pass"
