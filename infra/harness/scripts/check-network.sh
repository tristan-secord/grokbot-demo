#!/usr/bin/env bash
# T2 network checks. Three modes:
#
#   scripts/check-network.sh [PROJECT_ID]
#       From a workstation, after `terraform apply`. Creates two throwaway VMs with
#       no external IP and deletes them on exit:
#         - a task VM in harness-tasks, running as harness-task-vm;
#         - a VM in harness-proxy with no service account, standing in for the
#           proxy (T6) to check the Cloud NAT path.
#       Then checks:
#         - neither VM has an external IP (`gcloud compute instances describe`);
#         - the only SSH ingress in the network is from IAP 35.235.240.0/20, and the
#           NAT IP (the network's only public address) refuses port 22;
#         - `gcloud compute ssh --tunnel-through-iap` works;
#         - `probe` (below) passes on the task VM;
#         - `nat-probe` on the proxy-subnet VM prints the static NAT IP;
#         - VPC flow logs and firewall logs record the task VM's denied attempts.
#       Set TASK_VM=<name> to probe an existing task VM instead of creating one
#       (it is not deleted). Set KEEP_VMS=1 to keep the throwaway VMs.
#
#   scripts/check-network.sh probe
#       On a task VM, with no proxy configured. Google APIs resolve to
#       private.googleapis.com and answer; api.anthropic.com, github.com,
#       webhook.site and other direct connections fail. To run it on an existing
#       task VM by hand:
#         gcloud compute ssh VM --zone ZONE --tunnel-through-iap \
#           --command 'bash -s -- probe' < infra/harness/scripts/check-network.sh
#
#   scripts/check-network.sh nat-probe EXPECTED_IP
#       On a VM in the proxy subnet. Its internet egress IP equals EXPECTED_IP.
#
# Workstation mode requires gcloud (authenticated) and jq, and permission to create
# VMs, act as harness-task-vm, use IAP TCP forwarding and read logs (project Owner
# has all of these). Environment: REGION (us-central1), ZONE ($REGION-a),
# MACHINE_TYPE (e2-small), LOG_WAIT seconds to wait for logs (600).

set -euo pipefail

failures=0
pass() { echo "PASS: $*"; }
fail() {
  echo "FAIL: $*"
  failures=$((failures + 1))
}

curl_code() { # url -> HTTP status, or 000 when no connection was made
  curl --noproxy '*' -sS -o /dev/null -w '%{http_code}' \
    --connect-timeout 8 --max-time 15 "$1" 2>/dev/null || true
}

probe() {
  unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY no_proxy NO_PROXY
  local md=http://169.254.169.254/computeMetadata/v1/instance
  echo "== probe on $(curl -s --max-time 5 -H 'Metadata-Flavor: Google' "$md/name" || hostname)"

  local ext
  ext="$(curl -s -f --max-time 5 -H 'Metadata-Flavor: Google' "$md/network-interfaces/0/access-configs/0/external-ip" || true)"
  if [[ -z "$ext" ]]; then
    pass "no external IP (metadata server)"
  else
    fail "external IP $ext is attached"
  fi

  local host ip code
  for host in storage.googleapis.com www.googleapis.com secretmanager.googleapis.com; do
    ip="$(getent ahostsv4 "$host" | awk 'NR==1 {print $1}' || true)"
    if [[ "$ip" =~ ^199\.36\.153\.(8|9|10|11)$ ]]; then
      pass "$host resolves to private.googleapis.com ($ip)"
    else
      fail "$host resolves to '${ip:-nothing}', not private.googleapis.com"
    fi
  done
  for url in https://storage.googleapis.com/storage/v1/b \
    https://www.googleapis.com/discovery/v1/apis \
    https://secretmanager.googleapis.com/; do
    code="$(curl_code "$url")"
    # Any HTTP status (even 401 or 404) proves the connection; IAM is not tested here.
    if [[ "$code" != "000" ]]; then
      pass "reachable: $url (HTTP $code)"
    else
      fail "unreachable: $url"
    fi
  done

  for host in api.anthropic.com github.com webhook.site registry.npmjs.org api.linear.app example.com; do
    getent ahostsv4 "$host" | awk '{print $1}' | sort -u | while read -r ip; do
      echo "BLOCKED_IP $host $ip"
    done || true
    code="$(curl_code "https://$host/")"
    if [[ "$code" == "000" ]]; then
      pass "blocked: https://$host/"
    else
      fail "direct connection to https://$host/ succeeded (HTTP $code)"
    fi
  done
  for target in 1.1.1.1/443 8.8.8.8/53; do
    echo "BLOCKED_IP raw ${target%/*}"
    if timeout 8 bash -c "exec 3<>/dev/tcp/$target" 2>/dev/null; then
      fail "raw TCP to $target succeeded"
    else
      pass "blocked: raw TCP to $target"
    fi
  done

  echo
  if [[ "$failures" -gt 0 ]]; then
    echo "probe: $failures failure(s)"
    return 1
  fi
  echo "probe: pass"
}

nat_probe() {
  local expected="$1" got=""
  echo "== nat-probe on $(hostname)"
  for url in https://api.ipify.org https://ifconfig.me/ip; do
    got="$(curl -sS --max-time 15 "$url" 2>/dev/null || true)"
    [[ -n "$got" ]] && break
  done
  echo "egress IP: ${got:-none}"
  if [[ "$got" == "$expected" ]]; then
    echo "nat-probe: pass (egress leaves through the static NAT IP)"
  else
    echo "nat-probe: FAIL (expected $expected)"
    return 1
  fi
}

workstation() {
  # Globals, not locals: the EXIT trap reads them after this function returns.
  project="${1:-${PROJECT_ID:-spaces-poc-513618}}"
  zone="${ZONE:-${REGION:-us-central1}-a}"
  created=()
  local region="${REGION:-us-central1}"
  local machine="${MACHINE_TYPE:-e2-small}"
  local log_wait="${LOG_WAIT:-600}"
  local task_sa="harness-task-vm@${project}.iam.gserviceaccount.com"
  local self="${BASH_SOURCE[0]}"
  local suffix
  suffix="$(date +%s | tail -c 6)$((RANDOM % 10))"
  local task_vm="${TASK_VM:-harness-check-net-task-$suffix}"
  local nat_vm="harness-check-net-nat-$suffix"
  local start
  start="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

  command -v gcloud >/dev/null || { echo "gcloud not found"; exit 2; }
  command -v jq >/dev/null || { echo "jq not found"; exit 2; }

  cleanup() {
    if [[ "${KEEP_VMS:-0}" == "1" || ${#created[@]} -eq 0 ]]; then
      [[ ${#created[@]} -gt 0 ]] && echo "KEEP_VMS=1: left ${created[*]} in $zone"
      return
    fi
    echo "Deleting ${created[*]}"
    gcloud compute instances delete "${created[@]}" --project "$project" --zone "$zone" --quiet || true
  }
  trap cleanup EXIT

  echo "Project $project, zone $zone"
  local nat_ip
  nat_ip="$(gcloud compute addresses describe harness-proxy-nat --project "$project" \
    --region "$region" --format='value(address)')"
  echo "Static NAT IP: $nat_ip"
  echo

  echo "== network configuration"
  local subnet
  for subnet in harness-tasks harness-proxy; do
    local sd
    sd="$(gcloud compute networks subnets describe "$subnet" --project "$project" --region "$region" --format=json)"
    if [[ "$(jq -r '.logConfig.enable // false' <<<"$sd")" == "true" ]]; then
      pass "$subnet: VPC flow logs on"
    else
      fail "$subnet: VPC flow logs off"
    fi
    if [[ "$(jq -r '.privateIpGoogleAccess // false' <<<"$sd")" == "true" ]]; then
      pass "$subnet: Private Google Access on"
    else
      fail "$subnet: Private Google Access off"
    fi
  done
  local ssh_rules
  ssh_rules="$(gcloud compute firewall-rules list --project "$project" \
    --filter='network ~ /networks/harness$ AND direction=INGRESS AND disabled=false' --format=json |
    jq -r '
      def opens22:
        .IPProtocol == "all"
        or (.IPProtocol == "tcp" and (
          (.ports // []) as $p
          | ($p | length) == 0
            or ($p | any(. == "22" or (test("-") and (split("-") | map(tonumber) | .[0] <= 22 and .[1] >= 22))))));
      .[]
      | select((.allowed // []) | any(opens22))
      | select((.sourceRanges // []) != ["35.235.240.0/20"] or .sourceTags != null or .sourceServiceAccounts != null)
      | .name')"
  if [[ -z "$ssh_rules" ]]; then
    pass "only IAP (35.235.240.0/20) may reach port 22"
  else
    fail "ingress rules open port 22 beyond IAP: $(tr '\n' ' ' <<<"$ssh_rules")"
  fi
  if timeout 10 bash -c "exec 3<>/dev/tcp/$nat_ip/22" 2>/dev/null; then
    fail "plain SSH to the NAT IP $nat_ip connected"
  else
    pass "plain SSH from the internet to $nat_ip fails"
  fi
  echo

  local common=(--project "$project" --zone "$zone" --machine-type "$machine" --no-address
    --image-family debian-12 --image-project debian-cloud --labels purpose=check-network)
  if [[ -z "${TASK_VM:-}" ]]; then
    echo "Creating task VM $task_vm"
    gcloud compute instances create "$task_vm" "${common[@]}" --subnet harness-tasks \
      --service-account "$task_sa" --scopes cloud-platform >/dev/null
    created+=("$task_vm")
  fi
  echo "Creating proxy-subnet VM $nat_vm"
  gcloud compute instances create "$nat_vm" "${common[@]}" --subnet harness-proxy \
    --no-service-account --no-scopes >/dev/null
  created+=("$nat_vm")
  echo

  echo "== external IPs"
  local vm
  for vm in "$task_vm" "$nat_vm"; do
    local nat_ips
    nat_ips="$(gcloud compute instances describe "$vm" --project "$project" --zone "$zone" --format=json |
      jq -r '[.networkInterfaces[].accessConfigs[]? | .natIP // "ephemeral"] | join(",")')"
    if [[ -z "$nat_ips" ]]; then
      pass "$vm has no external IP"
    else
      fail "$vm has external IP(s): $nat_ips"
    fi
  done
  echo

  local ssh=(gcloud compute ssh --project "$project" --zone "$zone" --tunnel-through-iap
    --quiet --strict-host-key-checking=no)
  echo "== IAP SSH (waiting for boot)"
  for vm in "$task_vm" "$nat_vm"; do
    local ok=0 _
    for _ in $(seq 1 20); do
      if "${ssh[@]}" "$vm" --command true </dev/null >/dev/null 2>&1; then
        ok=1
        break
      fi
      sleep 15
    done
    if [[ "$ok" == 1 ]]; then
      pass "gcloud compute ssh --tunnel-through-iap $vm"
    else
      fail "gcloud compute ssh --tunnel-through-iap $vm did not connect within 5 minutes"
    fi
  done
  echo

  local probe_out
  probe_out="$("${ssh[@]}" "$task_vm" --command 'bash -s -- probe' <"$self" 2>&1)" || true
  grep -v '^BLOCKED_IP ' <<<"$probe_out"
  if grep -qx 'probe: pass' <<<"$probe_out"; then
    pass "probe on $task_vm"
  else
    fail "probe on $task_vm"
  fi
  echo

  if "${ssh[@]}" "$nat_vm" --command "bash -s -- nat-probe $nat_ip" <"$self" 2>&1; then
    pass "proxy-subnet egress leaves through $nat_ip"
  else
    fail "proxy-subnet egress does not leave through $nat_ip"
  fi
  echo

  echo "== logs of denied attempts from $task_vm (waiting up to ${log_wait}s)"
  local blocked_ips
  blocked_ips="$(awk '/^BLOCKED_IP / {print $3}' <<<"$probe_out" | sort -u | jq -R . | jq -sc .)"
  local flow_filter fw_filter flows=0 drops=0 denied=0 waited=0
  flow_filter="logName=\"projects/$project/logs/compute.googleapis.com%2Fvpc_flows\" AND jsonPayload.src_instance.vm_name=\"$task_vm\" AND timestamp>=\"$start\""
  fw_filter="logName=\"projects/$project/logs/compute.googleapis.com%2Ffirewall\" AND jsonPayload.instance.vm_name=\"$task_vm\" AND jsonPayload.disposition=\"DENIED\" AND timestamp>=\"$start\""
  while :; do
    local fl
    fl="$(gcloud logging read "$flow_filter" --project "$project" --limit 1000 --format=json)"
    flows="$(jq --argjson ips "$blocked_ips" '[.[] | select(.jsonPayload.connection.dest_ip as $d | $ips | index($d))] | length' <<<"$fl")"
    drops="$(jq --argjson ips "$blocked_ips" '[.[] | select((.jsonPayload.connection.dest_ip as $d | $ips | index($d)) and .jsonPayload.disposition == "DROPPED")] | length' <<<"$fl")"
    denied="$(gcloud logging read "$fw_filter" --project "$project" --limit 1000 --format=json | jq 'length')"
    if [[ "$flows" -gt 0 && "$denied" -gt 0 ]] || [[ "$waited" -ge "$log_wait" ]]; then
      break
    fi
    sleep 30
    waited=$((waited + 30))
  done
  if [[ "$flows" -gt 0 ]]; then
    pass "VPC flow logs: $flows record(s) to blocked destinations ($drops with disposition DROPPED)"
  else
    fail "VPC flow logs: no record of the blocked destinations after ${waited}s"
  fi
  if [[ "$denied" -gt 0 ]]; then
    pass "firewall logs: $denied DENIED record(s) from harness-task-deny-all-egress"
  else
    fail "firewall logs: no DENIED record after ${waited}s"
  fi
  echo "  query: gcloud logging read '$flow_filter' --project $project"

  echo
  if [[ "$failures" -gt 0 ]]; then
    echo "check-network: $failures failure(s)"
    exit 1
  fi
  echo "check-network: pass"
}

case "${1:-}" in
  probe) probe ;;
  nat-probe) nat_probe "${2:?usage: check-network.sh nat-probe EXPECTED_IP}" ;;
  *) workstation "$@" ;;
esac
