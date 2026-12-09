# Scout: infrastructure

Terraform for **Scout** (Linear ENG-31, plan item S2): a small GCP Spot VM that runs a Researcher bot in a headless [Orca](https://github.com/stablyai/orca) server. Scout does public-web research only through Anthropic's hosted web search and web fetch tools, so at runtime its only internet destination is `api.anthropic.com`. It holds the Anthropic API key and nothing else: no GitHub, Linear, Drive or Slack credentials. Dev and Org VMs call it over the private network and get text and citations back. Treat everything Scout returns as untrusted data.

It follows the `infra/orca-poc` pattern (merged PR #36): its own root module with its own state, its own VPC, a Cloud NGFW firewall policy with an FQDN egress allowlist, Secret Manager containers only, and a startup script that installs a pinned Orca release checked by sha256. The VM's scripts live in `images/scout/` (`infra/` stays Terraform-only). It is applied and destroyed independently of `infra/harness` and `infra/orca-poc`; it reads `orca-poc-vpc` and adds a peering and one firewall rule to it (see "Reaching Scout from other VMs").

## Files

| File | Contents |
| --- | --- |
| `versions.tf` | Terraform >= 1.5, `google ~> 6.0`, partial `gcs` backend, `default_labels = { purpose = "scout" }`. |
| `variables.tf` | Inputs; see "Variables". |
| `apis.tf` | Project services for the network and VM (`disable_on_destroy = false`). |
| `network.tf` | `scout-vpc`, `scout-subnet`, Cloud Router and NAT, private DNS zone for Private Google Access. |
| `firewall.tf` | `scout-fw-policy`: ingress from client ranges and health checkers (IAP SSH only when `allow_iap_ssh`); FQDN egress allowlist; deny-all. |
| `peering.tf` | Peering with each VPC in `client_vpcs`, and the egress rule added to each client VPC's firewall policy. |
| `identity.tf` | From ENG-32: the IAM, Logging and Secret Manager APIs, the `scout-vm` service account, its log-writer role, the `scout-anthropic-api-key` secret and its per-secret accessor binding, outputs. |
| `compute.tf` | Internal address, Spot instance template, regional managed instance group, health check, internal passthrough load balancer. |
| `outputs.tf` | Load-balancer address, port, group name, client ranges (service account and secret ID outputs are in `identity.tf`). |
| `test/scout.tftest.hcl` | Offline plan tests with a mocked provider. |
| `test/identity.tftest.hcl` | From ENG-32: offline checks of the service account and secret bindings. |
| `backend.hcl.example`, `terraform.tfvars.example` | Templates for the git-ignored `backend.hcl` and `terraform.tfvars`. |
| `../../images/scout/startup.sh` | Startup script: installs nftables, Node.js, Claude Code and Orca (all pinned), the helpers and `orca.service`. |
| `../../images/scout/orca.service` | systemd unit: `orca-ide serve` as user `orca`, after the metadata block and the secret loader. |
| `../../images/scout/scout-block-metadata.sh` | `/usr/local/bin/scout-block-metadata`: nftables rule that keeps user `orca` off the metadata server. |
| `../../images/scout/scout-load-secrets.sh` | `/usr/local/bin/scout-load-secrets`: writes `/etc/orca/secrets.env` (0600) from Secret Manager. |
| `../../images/scout/scout-pair.sh` | `/usr/local/bin/scout-pair`: pairing link addressed to the load balancer. |

## What it creates

All in `spaces-poc-513618`, region `us-central1`. Every resource that supports labels has `purpose=scout`.

| Resource | Name | Notes |
| --- | --- | --- |
| VPC | `scout-vpc` | Custom mode. Firewall policy evaluated `BEFORE_CLASSIC_FIREWALL`. |
| Subnet | `scout-subnet` (`10.61.0.0/24`) | Private Google Access on. Must not overlap a peered VPC. |
| Cloud Router, Cloud NAT | `scout-router`, `scout-nat` | Outbound for `scout-subnet` only. The firewall policy decides where it may go. |
| Private DNS zone | `scout-googleapis` | `*.googleapis.com` to `private.googleapis.com` (199.36.153.8/30), visible in `scout-vpc` only. |
| Firewall policy | `scout-fw-policy` + association | Rules in "Firewall rules". |
| Service account | `scout-vm` | Defined in `identity.tf` (ENG-32). `roles/logging.logWriter` on the project; `secretAccessor` on `scout-anthropic-api-key` only. No other role. |
| Secret | `scout-anthropic-api-key` | Container only. No version or value in code or state. |
| Internal address | `scout-ilb` | Reserved in `scout-subnet`. The one address clients dial. |
| Instance template | `scout-*` | `e2-medium`, Debian 12, 20 GB pd-balanced, **Spot** (`instance_termination_action = STOP`; GCP rejects `DELETE` in a managed instance group), Shielded VM, no external IP, OS Login, project SSH keys blocked, serial port off. |
| Managed instance group | `scout-mig` (regional) | Target size `instance_count` (1). Zones a, b, c, f with target shape `ANY`, so a preempted VM comes back wherever Spot capacity exists. Autohealing on the Orca port after 15 minutes. |
| Health check | `scout-orca` (regional, TCP) | Orca port. Used by the load balancer and autohealing. |
| Internal load balancer | backend service and forwarding rule `scout-orca` | Passthrough TCP on `scout-ilb:16768`. |
| Peering | `scout-to-orca-poc-vpc`, `orca-poc-vpc-to-scout` | Both halves, created here. |
| Rule in `orca-poc-fw-policy` | `scout-allow-egress-to-scout` (priority 1300) | Lets `orca-poc-vpc` VMs reach `scout-ilb/32` on tcp:16768. That policy otherwise denies all egress. |

On the VM: `/opt/orca` (Orca `v1.4.299`), `/usr/local/bin/{node,npm,npx,claude}` (Node `26.14.0`, Claude Code `2.1.332`), `orca.service` running `orca-ide serve --port 16768 --bind 0.0.0.0 --no-pairing --refuse-public`, `/etc/orca/orca.env` (non-secret settings, telemetry and auto-update off as in orca-poc), `/etc/orca/secrets.env` (root 0600, `ANTHROPIC_API_KEY` only), `/etc/orca/managed-policy.json`.

## Variables

| Variable | Default | Notes |
| --- | --- | --- |
| `project_id`, `region` | `spaces-poc-513618`, `us-central1` | |
| `zones` | `us-central1-a`, `-b`, `-c`, `-f` | Where the group may place the Spot VM. |
| `subnet_cidr` | `10.61.0.0/24` | Next to `orca-poc-subnet` (`10.60.0.0/24`). |
| `instance_count` | `1` | At least 1. |
| `machine_type`, `boot_disk_size_gb`, `boot_image` | `e2-medium`, `20`, `debian-cloud/debian-12` | |
| `client_source_ranges` | `["10.60.0.0/24"]` | Who may reach the Orca port. Default: `orca-poc-subnet`, where the current dev VM `orca-poc-vm` (10.60.0.2) lives. `0.0.0.0/0` is rejected. |
| `client_vpcs` | `[{ network = "orca-poc-vpc", firewall_policy = "orca-poc-fw-policy" }]` | VPCs peered with `scout-vpc`; for each one with `firewall_policy`, an egress rule to Scout is added to that policy at `egress_rule_priority` (default 1300). |
| `allow_iap_ssh` | `false` | SSH from IAP (35.235.240.0/20). Off so ingress is only from `client_source_ranges`. Set `true` for pairing and the checks below, then back to `false`. |
| `orca_version`, `orca_sha256`, `orca_port` | `1.4.299`, `76dd881e…eb53d`, `16768` | Same pins and port as orca-poc. |
| `node_version`, `node_sha256`, `claude_code_version` | `26.14.0`, `a7fa9204…4341c`, `2.1.332` | Same pins as orca-poc. |

## Reaching Scout from other VMs

Clients dial `ws://<ilb_address>:16768` (output `ilb_address`). The load balancer keeps that address while Spot preemption replaces the VM behind it.

**Chosen: VPC peering plus an internal load balancer.** `scout-vpc` is peered with each client VPC (both halves are in this module, so `infra/orca-poc` files are untouched), and because `orca-poc-fw-policy` ends in a deny-all egress, a rule is added to that policy allowing egress to `scout-ilb/32` on the Orca port only. Peering exchanges subnet routes only. Scout's own policy allows ingress only from `client_source_ranges` (plus health checkers, and IAP SSH only while `allow_iap_ssh` is true) and denies all egress, including into the client VPCs, so Scout cannot open connections to the dev VMs; it only answers.

**Giving a new VM access:**

- New VM in a VPC that is already peered (for example a second dev VM in `orca-poc-subnet`): nothing to do if its subnet is already in `client_source_ranges`; otherwise add the subnet CIDR there.
- New VM in a new VPC (for example the Org VM): add the subnet CIDR to `client_source_ranges`, add `{ network = "<vpc>", firewall_policy = "<its policy, if it denies egress>" }` to `client_vpcs`, and apply. The new VPC's subnets must not overlap `10.61.0.0/24`. Peering is not transitive, so each client VPC is listed itself.

**Alternatives considered:**

| Option | For | Against |
| --- | --- | --- |
| Private Service Connect: a service attachment on the Scout load balancer and a PSC endpoint in each client VPC | One-directional by construction (no route exchange), overlapping CIDRs are fine, each consumer is accepted explicitly. The better long-term shape once there are several client VPCs. | Needs a PSC NAT subnet, an endpoint and an address per client VPC; Scout sees the PSC NAT addresses instead of the client's, so ingress can't be limited per client range in `scout-fw-policy`. More moving parts for one client today. |
| Put Scout in `orca-poc-vpc` | No peering. | Scout would share `orca-poc-fw-policy` and its NAT with a VM that holds GitHub, Linear and Slack tokens, and Scout's narrow egress would have to be written into the orca-poc root. |
| One shared VPC (or Shared VPC host project) for all bot VMs | Simplest routing as VMs are added. | Re-homing the existing `orca-poc-vm`; a larger change than this ticket. |

## Firewall rules (`scout-fw-policy`)

| Priority | Direction | Action | Match |
| --- | --- | --- | --- |
| 1000 | Ingress | allow | From `client_source_ranges`, tcp:16768, to `scout-vm`. |
| 1010 | Ingress | allow | From 35.191.0.0/16 and 130.211.0.0/22 (Google health checkers), tcp:16768. |
| 1020 | Ingress | allow | From 35.235.240.0/20 (IAP), tcp:22. Created only when `allow_iap_ssh` is true (default false). |
| 64000 | Ingress | deny | Everything else. |
| 1050 | Egress | allow | 199.36.153.8/30 (`private.googleapis.com`) tcp:443: Secret Manager, Logging, Monitoring. |
| 1100 | Egress | allow | FQDNs tcp:443: `api.anthropic.com`; `github.com`, `objects.githubusercontent.com`, `release-assets.githubusercontent.com` (Orca release tarball); `registry.npmjs.org` (Claude Code); `nodejs.org`. |
| 1200 | Egress | allow | FQDNs tcp:80, 443: `deb.debian.org`, `security.debian.org`, `packages.cloud.google.com`. |
| 65000 | Egress | deny | Everything else, all logged. |

Not allowed, compared with orca-poc: `api.github.com`, `codeload.github.com`, Linear, Slack, Orca Cloud. Everything is logged; find denials in Logs Explorer with `logName="projects/spaces-poc-513618/logs/compute.googleapis.com%2Ffirewall"` and `jsonPayload.disposition="DENIED"`.

### Residual gaps

- The install hosts (GitHub release assets, npm, Node.js, Debian) are needed whenever the group recreates the VM (after preemption or autohealing), because the recreated VM gets a new boot disk and reinstalls. They stay reachable at runtime, so a prompt-injected agent could fetch from them. Scout holds no credential for any of them. Removing them needs a pre-built image (follow-up, not in this ticket).
- As in orca-poc: FQDN rules match the IPs each name resolves to, so other names on the same shared front ends (GitHub's and Fastly's CDNs) are reachable too; it is not SNI or L7 filtering. No wildcards.
- `*.googleapis.com` is reachable as a whole through the VIP; the service account's IAM (logs, one secret) is the control there.
- Claude Code's own client-side `WebFetch` tool fetches from the VM and is blocked by this allowlist. The Researcher bot must use the hosted server tools (`web_search`, `web_fetch`) on `api.anthropic.com`; configuring the bot is not part of this ticket.

## Metadata server

Google Cloud firewalls never filter the metadata server (169.254.169.254), which hands out the VM service account's tokens and with them `scout-anthropic-api-key`. `scout-block-metadata` (the first `ExecStartPre` of `orca.service`, run as root before every start) loads an nftables table `inet scout_metadata` that rejects every packet from user `orca` to 169.254.169.254, except DNS (udp and tcp 53, because the metadata server is the VM's resolver), and to `fd20:ce::254`. Every process Orca starts (terminals, Claude Code, the bot) runs as `orca`. root, the guest agent and the secret loader are unaffected. It runs `/usr/sbin/nft` by absolute path and sets its own root `PATH`, because the unit's `EnvironmentFile` gives every `ExecStartPre`, including root ones, the orca user's `PATH`, which has no `/usr/sbin`. Debian 12's `nftables` package installs only `/usr/sbin/nft`. If `nft` is missing or the rule does not load, the script fails and Orca does not start. `startup.sh` also stops with `FATAL: /usr/sbin/nft missing after installing nftables` before it installs the service, so a missing package shows up in the startup log and not as a restart loop.

The Anthropic key is still in the `orca` service's environment, which the bot can read; that is the one credential Scout is meant to hold.

## Checks that run without GCP credentials

```bash
terraform -chdir=infra/scout init -backend=false
terraform -chdir=infra/scout fmt -check -recursive
terraform -chdir=infra/scout validate
terraform -chdir=infra/scout test -test-directory=test   # Terraform 1.11+
shellcheck images/scout/*.sh
```

## Plan and apply (owner, with credentials)

Prerequisites as in `infra/orca-poc/README.md` (Terraform 1.5+, `gcloud auth application-default login`, the state bucket). `orca-poc-vpc` and `orca-poc-fw-policy` must exist (apply `infra/orca-poc` first), and priority 1300 must be free in `orca-poc-fw-policy`.

```bash
cp infra/scout/backend.hcl.example infra/scout/backend.hcl   # git-ignored
terraform -chdir=infra/scout init -backend-config=backend.hcl
terraform -chdir=infra/scout plan -out=tfplan                 # only creates (ENG-32 identity resources already applied stay unchanged); no google_secret_manager_secret_version
terraform -chdir=infra/scout apply tfplan
terraform -chdir=infra/scout plan                             # expect: No changes.
```

Add the key (the org's ZDR-covered Anthropic key, as for orca-poc), then replace the VM so it loads it:

```bash
read -rs -p "Anthropic API key (ZDR): " V && printf '%s' "$V" | gcloud secrets versions add scout-anthropic-api-key --project spaces-poc-513618 --data-file=-; unset V; echo
gcloud compute instance-groups managed rolling-action replace scout-mig --project spaces-poc-513618 --region us-central1
```

Terraform creates the empty secret only, so the key never reaches git, a tfvars file, shell history or Terraform state. To rotate, add a new version the same way and disable the old one (`gcloud secrets versions disable <n> --secret scout-anthropic-api-key --project spaces-poc-513618`), then replace the VM as above. Terraform does not track versions, so a later `plan` still shows no changes.

## Verify

IAP SSH is closed by default. Open it for the checks and pairing, and close it again afterwards:

```bash
terraform -chdir=infra/scout apply -var allow_iap_ssh=true
# ... checks below, and pairing ...
terraform -chdir=infra/scout apply                            # allow_iap_ssh back to false
```

Find the VM (its name and zone change after preemption) and SSH in through IAP:

```bash
gcloud compute instance-groups managed list-instances scout-mig --project spaces-poc-513618 --region us-central1
gcloud compute ssh <instance> --project spaces-poc-513618 --zone <zone> --tunnel-through-iap
```

On the Scout VM:

```bash
sudo journalctl -u google-startup-scripts --no-pager | grep scout-startup      # ends "done: Orca 1.4.299 on 0.0.0.0:16768"; no FATAL lines
systemctl show orca -p ActiveState -p NRestarts                                 # expect: ActiveState=active, NRestarts=0
sudo journalctl -u orca --no-pager -n 50 | grep -E 'scout-(block-metadata|load-secrets)'

# Egress: api.anthropic.com works (any HTTP status, e.g. 404), example.com is blocked (timeout).
sudo -u orca curl -sS -m 10 -o /dev/null -w '%{http_code}\n' https://api.anthropic.com/
sudo -u orca curl -sS -m 10 -o /dev/null -w '%{http_code}\n' https://example.com/    # expect: timed out, 000

# Metadata: refused for orca, works for root; DNS still works for orca.
sudo -u orca curl -sS -m 5 -H 'Metadata-Flavor: Google' http://169.254.169.254/computeMetadata/v1/instance/id   # expect: connection refused
sudo curl -sS -m 5 -H 'Metadata-Flavor: Google' http://169.254.169.254/computeMetadata/v1/instance/id; echo
sudo -u orca getent hosts api.anthropic.com
sudo nft list table inet scout_metadata
sudo journalctl -u orca --no-pager | grep -c 'FATAL'                            # expect: 0
```

From the dev VM (`orca-poc-vm`), and from a VM outside `client_source_ranges` (expect a timeout there):

```bash
timeout 5 bash -c '</dev/tcp/<ilb_address>/16768' && echo reachable
```

Pair a client (needs IAP SSH, so `allow_iap_ssh = true` while you do it): on the Scout VM run `sudo scout-pair` (prints an `orca://pair?code=…` link addressed to the load balancer; treat it as a credential), then on the dev VM `orca-ide --pairing-code '<pairingUrl>' status --json`.

## Preemption

Spot VMs can be preempted at any time. The template sets `instance_termination_action = STOP`, because GCP rejects a managed instance group whose template uses `DELETE` ("Spot virtual machines with termination action set to DELETE cannot be used with Managed Instance Groups."). Compute Engine stops the preempted VM, and per Google's Spot VM docs, "If Compute Engine stops one or more Spot VMs in a MIG, the group repeatedly tries to recreate those VMs using the specified instance template", in any of `zones` once capacity is available. The load-balancer address stays the same.

The group is stateless (no stateful disk), and Google's stateful-MIG docs say that when a stateless VM is recreated, its disks "are deleted or recreated from scratch". So a recreated VM boots from a new Debian disk, the startup script installs everything again (it runs on every boot), and first boot takes several minutes. **Orca's state on the disk is lost**: bot memory, the pairing offer and paired clients. Clients must pair again after a preemption. This follows Google's docs and has not been observed on a live preemption. After one, `gcloud compute instance-groups managed list-instances scout-mig ...` and the VM's creation time show whether it was recreated or restarted in place. Keeping the state would need a stateful disk in the group; it is listed as an open question on the PR.

## Stopping and destroying

Scale to zero by hand without destroying: `gcloud compute instance-groups managed resize scout-mig --size 0 --project spaces-poc-513618 --region us-central1` (the next apply sets it back to `instance_count`). Kill switch: disable the enabled versions of `scout-anthropic-api-key`, then resize to 0, as in orca-poc.

```bash
terraform -chdir=infra/scout destroy
```

Removes everything above except the project APIs, including the peering on `orca-poc-vpc` and the rule in `orca-poc-fw-policy`.

## Unconfirmed

Not verifiable without GCP:

- That a TCP health check from Google's (public) checker ranges passes while Orca runs with `--refuse-public`. The check needs only the TCP handshake, which the kernel completes before Orca looks at the client address; if it fails anyway, autohealing will keep replacing the VM (watch `gcloud compute instance-groups managed list-instances`).
- That Orca accepts connections addressed to the load-balancer address when bound to `0.0.0.0` (passthrough load balancers deliver packets with the forwarding-rule address unchanged; the guest agent adds the local route).
- That `orca-ide pair --address <ilb_address>` produces a link a dev VM can use over the peering.
- That the Debian 12 image's apt sources are only the three allowed hosts, and that it ships `gcloud` (the secret loader needs it).
- That no Orca or Claude Code feature Scout uses needs another host; look for `DENIED` entries in the firewall log.
- Spot capacity for `e2-medium` in `us-central1`.
