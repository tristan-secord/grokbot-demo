#!/usr/bin/env bash
# Builds the harness task image and publishes it to image family harness-task.
#
# Creates a builder VM (Debian 13, Shielded VM, no external IP, build subnet,
# harness-image-builder service account) whose startup script provisions it from
# images/harness-task (passed in metadata as a tar.gz). The script waits for the
# VM's guest attribute harness-build/status to read "done", stops the VM, creates
# the image from its boot disk with UEFI (Shielded VM) guest OS features, and
# deletes the VM. The VM is deleted on any failure too. No SSH is used.
#
# Usage: scripts/build-image.sh
# Environment (defaults in brackets): PROJECT_ID [spaces-poc-513618],
#   ZONE [us-central1-a], REGION [us-central1], SUBNET [harness-image-build],
#   IMAGE_FAMILY [harness-task], MACHINE_TYPE [e2-standard-4],
#   BUILDER_SA [harness-image-builder@PROJECT_ID.iam.gserviceaccount.com],
#   BUILD_TIMEOUT_SECONDS [1800].
# Requires: gcloud (authenticated), git, tar, base64.
# Prints the image name as the last line: "IMAGE=<name>".

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
image_src="$here/.."

PROJECT_ID="${PROJECT_ID:-spaces-poc-513618}"
ZONE="${ZONE:-us-central1-a}"
REGION="${REGION:-us-central1}"
SUBNET="${SUBNET:-harness-image-build}"
IMAGE_FAMILY="${IMAGE_FAMILY:-harness-task}"
MACHINE_TYPE="${MACHINE_TYPE:-e2-standard-4}"
BUILDER_SA="${BUILDER_SA:-harness-image-builder@${PROJECT_ID}.iam.gserviceaccount.com}"
BUILD_TIMEOUT_SECONDS="${BUILD_TIMEOUT_SECONDS:-1800}"
BUILDER_TAG="harness-image-builder"
POLL_SECONDS=15

sha="$(git -C "$here" rev-parse --short=8 HEAD)"
if [[ -n "$(git -C "$here" status --porcelain -- "$image_src")" ]]; then
  sha="${sha}-dirty"
fi
stamp="$(date -u +%Y%m%d-%H%M%S)"
IMAGE_NAME="${IMAGE_FAMILY}-${stamp}-${sha}"
BUILDER="harness-image-builder-${stamp}"

tmp="$(mktemp -d)"
builder_created=0
cleanup() {
  local rc=$?
  if [[ $builder_created -eq 1 ]]; then
    if [[ $rc -ne 0 ]]; then
      echo "== last serial console output of $BUILDER"
      gcloud compute instances get-serial-port-output "$BUILDER" \
        --project "$PROJECT_ID" --zone "$ZONE" 2>/dev/null | tail -n 60 || true
    fi
    echo "== deleting builder $BUILDER"
    gcloud compute instances delete "$BUILDER" --project "$PROJECT_ID" --zone "$ZONE" \
      --delete-disks=all --quiet || echo "WARNING: could not delete $BUILDER; delete it by hand" >&2
  fi
  rm -rf "$tmp"
  exit "$rc"
}
trap cleanup EXIT

echo "== packing image source ($image_src)"
tar -C "$image_src" -czf - provision.sh startup.sh versions.env files | base64 -w0 >"$tmp/src.b64"
size="$(wc -c <"$tmp/src.b64")"
# One metadata value may hold 256 KB.
if ((size > 250000)); then
  echo "image source is $size bytes base64; too large for instance metadata" >&2
  exit 1
fi

echo "== creating builder $BUILDER ($MACHINE_TYPE, $ZONE, subnet $SUBNET, no external IP)"
builder_created=1
gcloud compute instances create "$BUILDER" \
  --project "$PROJECT_ID" --zone "$ZONE" \
  --machine-type "$MACHINE_TYPE" \
  --subnet "projects/$PROJECT_ID/regions/$REGION/subnetworks/$SUBNET" \
  --no-address \
  --tags "$BUILDER_TAG" \
  --service-account "$BUILDER_SA" --no-scopes \
  --image-family debian-13 --image-project debian-cloud \
  --boot-disk-size 20GB --boot-disk-type pd-balanced \
  --shielded-secure-boot --shielded-vtpm --shielded-integrity-monitoring \
  --metadata enable-guest-attributes=TRUE \
  --metadata-from-file "startup-script=$image_src/startup.sh,harness-image-src=$tmp/src.b64"

echo "== waiting for provisioning (up to $BUILD_TIMEOUT_SECONDS s)"
deadline=$((SECONDS + BUILD_TIMEOUT_SECONDS))
status=""
while ((SECONDS < deadline)); do
  status="$(gcloud compute instances get-guest-attributes "$BUILDER" \
    --project "$PROJECT_ID" --zone "$ZONE" \
    --query-path harness-build/status --format 'value(value)' 2>/dev/null || true)"
  [[ "$status" == "done" || "$status" == "failed" ]] && break
  sleep "$POLL_SECONDS"
done
case "$status" in
  done) echo "builder reports done" ;;
  failed)
    echo "builder reports failed" >&2
    exit 1
    ;;
  *)
    echo "timed out after $BUILD_TIMEOUT_SECONDS s waiting for the builder" >&2
    exit 1
    ;;
esac

echo "== stopping builder"
gcloud compute instances stop "$BUILDER" --project "$PROJECT_ID" --zone "$ZONE" --quiet

echo "== creating image $IMAGE_NAME in family $IMAGE_FAMILY"
gcloud compute images create "$IMAGE_NAME" \
  --project "$PROJECT_ID" \
  --source-disk "$BUILDER" --source-disk-zone "$ZONE" \
  --family "$IMAGE_FAMILY" \
  --guest-os-features UEFI_COMPATIBLE,VIRTIO_SCSI_MULTIQUEUE,GVNIC \
  --description "Harness task image built from grokbot-demo $sha by images/harness-task/scripts/build-image.sh"

gcloud compute images describe "$IMAGE_NAME" --project "$PROJECT_ID" \
  --format 'table(name,family,status,diskSizeGb,guestOsFeatures[].type.list())'
echo "IMAGE=$IMAGE_NAME"
