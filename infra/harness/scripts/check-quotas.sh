#!/usr/bin/env bash
# Prints Compute Engine quotas against the plan's hard cap of 100 concurrent task VMs.
# VM size, region and zone are open questions in the plan, so this script reports
# what each quota allows per VM at 100 VMs instead of judging a machine type.
# Informational only: always exits 0 once the quotas are read.
#
# Usage: scripts/check-quotas.sh REGION [PROJECT_ID]
# Requires: gcloud (authenticated), jq, awk. compute.googleapis.com must be enabled.

set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "usage: $0 REGION [PROJECT_ID]" >&2
  exit 2
fi

REGION="$1"
PROJECT_ID="${2:-${PROJECT_ID:-spaces-poc-513618}}"
VM_CAP=100

project_quotas="$(gcloud compute project-info describe --project "$PROJECT_ID" --format=json | jq '.quotas')"
region_quotas="$(gcloud compute regions describe "$REGION" --project "$PROJECT_ID" --format=json | jq '.quotas')"

row() { # scope quotas metric unit
  local scope="$1" quotas="$2" metric="$3" unit="$4"
  local q limit usage
  q="$(jq -c --arg m "$metric" '.[] | select(.metric == $m)' <<<"$quotas")"
  if [[ -z "$q" ]]; then
    printf '%-8s %-28s %10s %10s  %s\n' "$scope" "$metric" "-" "-" "not reported"
    return
  fi
  limit="$(jq -r '.limit' <<<"$q")"
  usage="$(jq -r '.usage' <<<"$q")"
  awk -v s="$scope" -v m="$metric" -v l="$limit" -v u="$usage" -v cap="$VM_CAP" -v unit="$unit" 'BEGIN {
    free = l - u
    printf "%-8s %-28s %10g %10g  %g %s per VM at %d VMs (%g free now)\n", s, m, l, u, free / cap, unit, cap, free
  }'
}

echo "Project $PROJECT_ID, region $REGION, cap $VM_CAP concurrent task VMs"
echo
printf '%-8s %-28s %10s %10s  %s\n' "SCOPE" "METRIC" "LIMIT" "USAGE" "HEADROOM AT CAP"
row global "$project_quotas" CPUS_ALL_REGIONS vCPU
row region "$region_quotas" CPUS vCPU
row region "$region_quotas" INSTANCES instances
row region "$region_quotas" DISKS_TOTAL_GB GB
row region "$region_quotas" SSD_TOTAL_GB GB
row region "$region_quotas" IN_USE_ADDRESSES addresses
row region "$region_quotas" STATIC_ADDRESSES addresses
echo
echo "A quota supports the cap when its per-VM headroom is at least what one task VM needs."
echo "Task VMs get no external IP (T2), so the address quotas matter only for the proxy and Cloud NAT."
echo "Record the result under Open Question 8 (VM size, region and zone, and GCP quotas)."
