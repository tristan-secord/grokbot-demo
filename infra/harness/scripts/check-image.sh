#!/usr/bin/env bash
# Checks a harness task image (T3 acceptance). Boots a throwaway test VM from the
# image (Shielded VM on, no external IP, no service account, build subnet, tag
# harness-image-test), runs scripts/check-image-vm.sh on it over IAP SSH, and
# checks the VM's Shielded VM config from outside. Deletes the VM on exit.
# Prints PASS/FAIL per check; exits 0 only if every check passes.
#
# Usage: scripts/check-image.sh [IMAGE_NAME]   (default: latest in family harness-task)
# Environment (defaults in brackets): PROJECT_ID [spaces-poc-513618],
#   ZONE [us-central1-a], REGION [us-central1], SUBNET [harness-image-build],
#   IMAGE_FAMILY [harness-task], MACHINE_TYPE [e2-standard-2].
# Requires: gcloud (authenticated, with IAP tunnel access), jq.

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=SCRIPTDIR/../image/versions.env
# shellcheck source=../image/versions.env
source "$here/../image/versions.env"

PROJECT_ID="${PROJECT_ID:-spaces-poc-513618}"
ZONE="${ZONE:-us-central1-a}"
REGION="${REGION:-us-central1}"
SUBNET="${SUBNET:-harness-image-build}"
IMAGE_FAMILY="${IMAGE_FAMILY:-harness-task}"
MACHINE_TYPE="${MACHINE_TYPE:-e2-standard-2}"
TEST_TAG="harness-image-test"
VM="harness-image-check-$(date -u +%Y%m%d-%H%M%S)"

if [[ $# -gt 0 ]]; then
  image_args=(--image "$1" --image-project "$PROJECT_ID")
  image_label="$1"
else
  image_args=(--image-family "$IMAGE_FAMILY" --image-project "$PROJECT_ID")
  image_label="family $IMAGE_FAMILY"
fi

failures=0
pass() { echo "PASS: $*"; }
fail() {
  echo "FAIL: $*"
  failures=$((failures + 1))
}

vm_created=0
cleanup() {
  local rc=$?
  if [[ $vm_created -eq 1 ]]; then
    echo "== deleting test VM $VM"
    gcloud compute instances delete "$VM" --project "$PROJECT_ID" --zone "$ZONE" \
      --delete-disks=all --quiet || echo "WARNING: could not delete $VM; delete it by hand" >&2
  fi
  exit "$rc"
}
trap cleanup EXIT

echo "== creating test VM $VM from $image_label"
vm_created=1
gcloud compute instances create "$VM" \
  --project "$PROJECT_ID" --zone "$ZONE" \
  --machine-type "$MACHINE_TYPE" \
  --subnet "projects/$PROJECT_ID/regions/$REGION/subnetworks/$SUBNET" \
  --no-address \
  --tags "$TEST_TAG" \
  --no-service-account --no-scopes \
  "${image_args[@]}" \
  --shielded-secure-boot --shielded-vtpm --shielded-integrity-monitoring

echo "== outside checks"
desc="$(gcloud compute instances describe "$VM" --project "$PROJECT_ID" --zone "$ZONE" --format json)"
for key in enableSecureBoot enableVtpm enableIntegrityMonitoring; do
  if [[ "$(jq -r --arg k "$key" '.shieldedInstanceConfig[$k]' <<<"$desc")" == "true" ]]; then
    pass "shieldedInstanceConfig.$key is true"
  else
    fail "shieldedInstanceConfig.$key is not true"
  fi
done
if [[ "$(jq '[.networkInterfaces[].accessConfigs // [] | length] | add' <<<"$desc")" == "0" ]]; then
  pass "no external IP"
else
  fail "test VM has an external IP"
fi
source_image="$(gcloud compute disks describe "$VM" --project "$PROJECT_ID" --zone "$ZONE" --format 'value(sourceImage.basename())')"
echo "    boot disk image: $source_image"
features="$(gcloud compute images describe "$source_image" --project "$PROJECT_ID" --format json | jq -r '[.guestOsFeatures[].type] | join(",")')"
if [[ ",$features," == *,UEFI_COMPATIBLE,* ]]; then
  pass "image has guest OS feature UEFI_COMPATIBLE ($features)"
else
  fail "image lacks UEFI_COMPATIBLE ($features)"
fi

echo "== waiting for IAP SSH"
ssh_args=("$VM" --project "$PROJECT_ID" --zone "$ZONE" --tunnel-through-iap --quiet)
ready=0
for _ in $(seq 1 30); do
  if gcloud compute ssh "${ssh_args[@]}" --command true >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 10
done
if [[ $ready -eq 0 ]]; then
  fail "could not SSH to $VM through IAP"
else
  echo "== inside checks (on $VM)"
  set +e
  inside="$(gcloud compute ssh "${ssh_args[@]}" \
    --command "sudo bash -s -- '$CLAUDE_CODE_VERSION' '${NODE_VERSION%%.*}'" <"$here/check-image-vm.sh" 2>&1)"
  set -e
  echo "$inside"
  inside_pass="$(grep -c '^PASS: ' <<<"$inside" || true)"
  inside_fail="$(grep -c '^FAIL: ' <<<"$inside" || true)"
  failures=$((failures + inside_fail))
  if ((inside_pass == 0)); then
    fail "no inside check reported PASS"
  fi
fi

echo
if ((failures > 0)); then
  echo "check-image.sh: $failures check(s) failed"
  exit 1
fi
echo "check-image.sh: all checks passed"
