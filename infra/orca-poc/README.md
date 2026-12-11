# Orca POC: infrastructure

Terraform for one self-hosted [Orca](https://github.com/stablyai/orca) server (open source, MIT) in `spaces-poc-513618`, so we can try recreating our AI-agent bots in Orca. Orca runs headless with `orca-ide serve` as a systemd service on a VM with no public IP.

This is its own root module with its own state. It is applied and destroyed independently of `infra/harness` and does not reference any harness resource. The VM's scripts live in `images/orca-poc/` (`infra/` stays Terraform-only).

It does not touch, import or depend on the existing `cma-worker-vm`, `cma-worker@` service account, or the `cma-allow-*` / `cma-deny-all-egress` firewall rules; those sit in another network and do not apply to `orca-poc-vpc`.

## Files

| File | Contents |
| --- | --- |
| `versions.tf` | Terraform and provider versions (same as `infra/harness`: Terraform >= 1.5, `google ~> 6.0`), the partial `gcs` backend, the provider with `default_labels = { purpose = "orca-poc" }`. |
| `variables.tf` | Inputs; see "Variables" below. |
| `apis.tf` | Project services (`disable_on_destroy = false`). |
| `network.tf` | VPC, subnet, Cloud Router, Cloud NAT, private DNS zone for Private Google Access. |
| `firewall.tf` | Global network firewall policy: IAP ingress, FQDN egress allowlist, deny-all. |
| `iam.tf` | The VM's service account and its two project roles. |
| `secrets.tf` | Secret Manager containers and per-secret `secretAccessor` bindings. |
| `storage.tf` | ENG-53: one bot status updates bucket per user (`<users_name>-bot-status-updates`), owner `objectAdmin`, and the reader-only `chief-of-staff-reader` service account. Path layout: `docs/eng-53.md`. |
| `compute.tf` | The VM and its metadata (startup script and helper files from `images/orca-poc/`). |
| `outputs.tf` | Instance name, zone, internal IP, service account, secret IDs, SSH tunnel command. |
| `backend.hcl.example`, `terraform.tfvars.example` | Templates for the git-ignored `backend.hcl` and `terraform.tfvars`. |
| `developers.auto.tfvars` | Committed list of human users (`developers`): user name => Google account and optional GitHub login. Adding a user is a pull request against this file. |
| `../../images/orca-poc/startup.sh` | Startup script (runs as root on every boot): installs pinned git/Node.js/Claude Code/gh/Orca, writes the Orca managed policy and env file, installs and restarts `orca.service`. |
| `../../images/orca-poc/orca.service` | systemd unit, installed as `/etc/systemd/system/orca.service`. |
| `../../images/orca-poc/orca-poc-load-secrets.sh` | `/usr/local/bin/orca-poc-load-secrets`, the unit's `ExecStartPre`. |
| `../../images/orca-poc/orca-poc-pair.sh` | `/usr/local/bin/orca-poc-pair`, prints a pairing link for a client. |

The four files in `images/orca-poc/` reach the VM as instance metadata (`file()` in `compute.tf`). Editing one and applying updates the metadata in place; it takes effect at the next boot or when you rerun the startup script (`sudo google_metadata_script_runner startup`).

## What it creates

All in `spaces-poc-513618` (`var.project_id`), region `us-central1`, zone `us-central1-a`. Every resource that supports labels has `purpose=orca-poc`.

| Resource | Name | Notes |
| --- | --- | --- |
| Project APIs | Compute, Cloud DNS, IAM, IAP, Logging, Monitoring, Network Security (Cloud NGFW FQDN rules), Secret Manager, Cloud Storage | Never disabled on destroy (shared with other modules). |
| VPC | `orca-poc-vpc` | Custom mode. `network_firewall_policy_enforcement_order = BEFORE_CLASSIC_FIREWALL`, so the policy below is evaluated first. |
| Subnet | `orca-poc-subnet` (`10.60.0.0/24`) | `private_ip_google_access = true`. |
| Cloud Router, Cloud NAT | `orca-poc-router`, `orca-poc-nat` | Outbound for the subnet only. NAT logs errors. |
| Private DNS zone | `orca-poc-googleapis` (`googleapis.com.`) | Visible only in `orca-poc-vpc`. `private.googleapis.com` A 199.36.153.8-11, `*.googleapis.com` CNAME to it. |
| Network firewall policy | `orca-poc-fw-policy` + association `orca-poc-fw-policy-vpc` | Rules in "Egress allowlist" below. |
| Service account | `orca-poc-vm` | `roles/logging.logWriter`, `roles/monitoring.metricWriter` on the project; `roles/secretmanager.secretAccessor` on each of the four secrets below only. |
| Secret Manager secrets | `orca-anthropic-api-key`, `orca-github-token`, `orca-slack-token` (placeholder), `orca-linear-token` (placeholder) | Containers only. No versions and no values in code or state. |
| Bot status updates buckets (ENG-53) | `<users_name>-bot-status-updates`, one per entry in `developers` | Uniform access, public access prevention enforced, versioning on (noncurrent versions deleted after 30 days), label `user=<users_name>`. The entry's `google_account` gets `roles/storage.objectAdmin` on their bucket only. None are created while `developers` is empty. |
| Service account | `chief-of-staff-reader` | Reserved for the Chief of staff bot: `roles/storage.objectViewer` on every bot status updates bucket, nothing else. No key. |
| VM | `orca-poc-vm` | `e2-standard-4`, Debian 12, 50 GB pd-balanced, Shielded VM (secure boot, vTPM, integrity monitoring), no external IP, OS Login on, project-wide SSH keys blocked, serial port off, scope `cloud-platform` (access is limited by IAM). |

On the VM:

| Path | What |
| --- | --- |
| `/opt/orca` | Orca server tarball `v1.4.299`, root-owned. CLI: `/opt/orca/bin/orca-ide` (on Linux the CLI is `orca-ide`; a bare `orca` can be the GNOME screen reader). It bundles its own Node 24 runtime. |
| `/usr/local/bin/{node,npm,npx,claude,gh}` | Node.js `26.14.0` (for Claude Code), Claude Code `2.1.332`, gh `2.106.1`. |
| `orca.service` | `User=orca`, `Restart=always`, enabled (survives reboot), `NoNewPrivileges`, `ProtectSystem=full`. Runs `orca-ide serve --port 16768 --bind 127.0.0.1 --no-pairing --refuse-public --project-root /var/lib/orca/workspace`. |
| `/etc/orca/orca.env` | Non-secret service environment (0644): `ORCA_USER_DATA_PATH=/var/lib/orca/profile`, `ORCA_TELEMETRY_DISABLED=1`, `DO_NOT_TRACK=1`, `ORCA_BACKGROUND_LAUNCH=1`, `DISABLE_AUTOUPDATER=1`, `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` and `CLAUDE_CODE_AUTO_COMPACT_WINDOW=150000` (Claude Code; the auto-compact window for every bot on the host, owner-approved in ENG-56, see `docs/eng-56.md`), port, bind, `PATH`. |
| `/etc/orca/secrets.env` | root:root 0600, rewritten on every service start: `ANTHROPIC_API_KEY`, `GH_TOKEN` and `GITHUB_TOKEN`, `SLACK_TOKEN`, `LINEAR_API_KEY` for each secret that has an enabled version. Loaded by systemd into the service environment, so Claude Code and gh in Orca terminals see them. |
| `/etc/orca/managed-policy.json` | `{"disableUpdates": true, "disableTelemetry": true}`; see "Updates and telemetry". |
| `/var/lib/orca/{home,profile,workspace}` | `orca` user home, Orca state (`ORCA_USER_DATA_PATH`), project root. |
| `/var/lib/orca/pairing.json` | root:root 0600, written by `orca-poc-pair`. |

## Variables

| Variable | Default | Notes |
| --- | --- | --- |
| `project_id`, `region`, `zone` | `spaces-poc-513618`, `us-central1`, `us-central1-a` | |
| `subnet_cidr` | `10.60.0.0/24` | |
| `machine_type`, `boot_disk_size_gb`, `boot_image` | `e2-standard-4`, `50`, `debian-cloud/debian-12` | The scripts assume Debian 12 (gcloud preinstalled, apt). |
| `orca_version`, `orca_sha256` | `1.4.299`, `76dd881e…eb53d` | Install fails if the tarball's sha256 differs. |
| `orca_port` | `16768` | Not 6768, which is the Orca desktop app's own default port and is taken on any laptop running the app. |
| `orca_bind_address` | `127.0.0.1` | Literal IP only. Loopback plus an SSH forward is Orca's safe default. |
| `orca_allow_public_clients` | `false` | `--refuse-public` when false, `--allow-public` when true. See "Reaching Orca". |
| `node_version`, `node_sha256` | `26.14.0`, `a7fa9204…4341c` | nodejs.org `linux-x64.tar.gz`. |
| `claude_code_version` | `2.1.332` | npm `stable` tag when pinned. |
| `developers` | `{}`, set in the committed `developers.auto.tfvars` | Human users: user name => `{ google_account = "user:name@domain", github_login = optional }`. User names are lowercase letters, digits and hyphens, at most 44 characters. Today it drives the `<users_name>-bot-status-updates` buckets (ENG-53); it is meant to be reused for emails, GCP access, VPN and other per-user setup. Bucket names are global, so a taken name fails at apply. The seeded `tristan` entry has a placeholder account, so `plan` fails validation until it is replaced. |
| `gh_version`, `gh_sha256` | `2.106.1`, `1bbab1a7…5266d` | github.com/cli/cli release tarball. |

## Prerequisites

- Terraform 1.5 or newer, `gcloud`.
- `gcloud auth login` and `gcloud auth application-default login` as a principal that can create the resources above (Tristan, project Owner).
- To reach the VM: `roles/iap.tunnelResourceAccessor` and `roles/compute.osAdminLogin` (for `sudo`); project Owner already has both.
- The state bucket `spaces-poc-513618-harness-tfstate` from the `infra/harness` bootstrap. This module uses the prefix `infra/orca-poc`, so its state is separate.
- Cloud NGFW Standard is billed for FQDN rules (per GB processed); see the Cloud NGFW pricing page.

## Checks that run without GCP credentials

```bash
terraform -chdir=infra/orca-poc init -backend=false
terraform -chdir=infra/orca-poc validate
terraform -chdir=infra/orca-poc fmt -check -recursive
shellcheck images/orca-poc/*.sh
```

## Plan and apply (Tristan, with credentials)

```bash
cd infra/orca-poc
cp backend.hcl.example backend.hcl   # git-ignored
cd ../..
terraform -chdir=infra/orca-poc init -backend-config=backend.hcl
terraform -chdir=infra/orca-poc plan -out=tfplan
```

On a clean project the plan shows only creates and no `google_secret_manager_secret_version`.

```bash
terraform -chdir=infra/orca-poc apply tfplan
terraform -chdir=infra/orca-poc plan     # expect: No changes.
```

The VM boots with no secret values; Orca starts anyway and logs which secrets are missing. First boot downloads about 70 MB (Orca) plus Node.js and Claude Code; follow it with `journalctl -u google-startup-scripts -f` (see "Verify").

## Secret values (Tristan, by hand)

The Anthropic key must be the organization's **ZDR-covered** API key. Never use the key built for hosted Managed Agents.

Read each value with `read -s` (not echoed, not in shell history) and pass it on stdin (`--data-file=-`), so it never appears in code, Terraform state or history:

```bash
PROJECT=spaces-poc-513618

read -rs -p "Anthropic API key (ZDR): " V && printf '%s' "$V" | gcloud secrets versions add orca-anthropic-api-key --project "$PROJECT" --data-file=-; unset V; echo
read -rs -p "GitHub token: "            V && printf '%s' "$V" | gcloud secrets versions add orca-github-token      --project "$PROJECT" --data-file=-; unset V; echo
read -rs -p "Slack token: "             V && printf '%s' "$V" | gcloud secrets versions add orca-slack-token       --project "$PROJECT" --data-file=-; unset V; echo
read -rs -p "Linear API key: "          V && printf '%s' "$V" | gcloud secrets versions add orca-linear-token      --project "$PROJECT" --data-file=-; unset V; echo
```

Slack and Linear are placeholders; leave them empty until needed. Then restart the service so it reloads them:

```bash
gcloud compute ssh orca-poc-vm --project spaces-poc-513618 --zone us-central1-a --tunnel-through-iap \
  --command 'sudo systemctl restart orca'
```

The loader accepts single-line values made of `A-Z a-z 0-9 . _ : / + = -` (every Anthropic, GitHub, Slack and Linear token format) and skips anything else with a log line, so a stray quote cannot break the systemd environment file. Terraform does not track versions, so a later `plan` still shows no changes.

## Reaching Orca from a laptop

Orca listens on `127.0.0.1:16768` on the VM. Forward it over SSH through IAP (Terraform prints this as `ssh_tunnel_command`):

```bash
gcloud compute ssh orca-poc-vm --project spaces-poc-513618 --zone us-central1-a \
  --tunnel-through-iap -- -N -L 16768:127.0.0.1:16768
```

Use the same local port (16768): the pairing link names `ws://127.0.0.1:16768`.

Get a pairing link (the service runs with `--no-pairing`, so no link is ever written to the journal; this asks the running server for one with `orca-ide pair`):

```bash
gcloud compute ssh orca-poc-vm --project spaces-poc-513618 --zone us-central1-a --tunnel-through-iap \
  --command 'sudo orca-poc-pair'
```

It prints JSON and keeps a copy in `/var/lib/orca/pairing.json` (root only). `result.pairingUrl` (`orca://pair?code=…`) is the pairing code; treat it as a credential. An unused offer is reused; `sudo orca-poc-pair --rotate` replaces it. With the tunnel open, either:

- in the Orca desktop app: **Settings → Remote Orca Servers → Add Server**, paste the link; or
- with the CLI: `orca-ide --pairing-code '<pairingUrl>' status --json`.

List or revoke paired clients on the VM: `sudo -u orca env HOME=/var/lib/orca/home ORCA_USER_DATA_PATH=/var/lib/orca/profile /opt/orca/bin/orca-ide pair devices` (and `pair revoke <id>`).

`gcloud compute start-iap-tunnel orca-poc-vm 16768 --local-host-port=localhost:16768` does **not** work with the default bind: IAP connects to the VM's internal IP, not loopback. It works only with `orca_bind_address = "0.0.0.0"` (or the internal IP), and then Orca sees clients from 35.235.240.0/20, which it treats as public, so it also needs `orca_allow_public_clients = true`. The firewall already allows the Orca port from the IAP range for that case. Prefer the SSH forward.

## Verify

On the VM (`gcloud compute ssh orca-poc-vm --project spaces-poc-513618 --zone us-central1-a --tunnel-through-iap`):

```bash
sudo journalctl -u google-startup-scripts --no-pager | grep orca-poc   # install log; ends "done: Orca 1.4.299 on 127.0.0.1:16768"
systemctl status orca
sudo journalctl -u orca --no-pager -n 100   # orca-poc-load-secrets lines say which secrets loaded or are not populated yet

sudo -u orca env HOME=/var/lib/orca/home ORCA_USER_DATA_PATH=/var/lib/orca/profile \
  /opt/orca/bin/orca-ide status --json
```

Expect `runtime.reachable: true`, `appVersion: "1.4.299"` and `remoteUpdateSupport.reason: "disabled-by-host-policy"`. The journal should show `orcad is bound to 127.0.0.1 (local only)`, `relay offline` and `Pairing unavailable: disabled_by_operator`.

Telemetry switches (prints names and values of these two variables only, never secrets):

```bash
grep -E '^(ORCA_TELEMETRY_DISABLED|DO_NOT_TRACK)=' /etc/orca/orca.env
sudo tr '\0' '\n' < /proc/"$(systemctl show -p MainPID --value orca)"/environ | grep -E '^(ORCA_TELEMETRY_DISABLED|DO_NOT_TRACK)='
cat /etc/orca/managed-policy.json
```

Pinned versions: `head -1 /opt/orca/VERSION`, `node --version`, `claude --version`, `gh --version`.

Secret files: `sudo stat -c '%a %U:%G' /etc/orca/secrets.env` should print `600 root:root`. Do not `cat` it.

## Stopping

```bash
gcloud compute instances stop orca-poc-vm --project spaces-poc-513618 --zone us-central1-a
```

Starting it again (`instances start`) reruns the startup script and starts `orca.service`.

**Kill switch**: disable every enabled secret version, then stop the VM. At its next start the loader finds no enabled versions and writes an empty `secrets.env`.

```bash
PROJECT=spaces-poc-513618
for s in orca-anthropic-api-key orca-github-token orca-slack-token orca-linear-token; do
  for v in $(gcloud secrets versions list "$s" --project "$PROJECT" --filter='state=ENABLED' --format='value(name)'); do
    gcloud secrets versions disable "$v" --secret "$s" --project "$PROJECT"
  done
done
gcloud compute instances stop orca-poc-vm --project "$PROJECT" --zone us-central1-a
```

Disabling a version does not revoke the token: copies already loaded remain in `/etc/orca/secrets.env` on the stopped disk until the next start, and in anything an agent saved. If a token may have leaked, also revoke it at the source (Anthropic Console, GitHub, Slack, Linear). Undo with `gcloud secrets versions enable`.

## Changing a pinned version

Set `orca_version` and `orca_sha256` (or the Node, Claude Code or gh pair) in `terraform.tfvars`, apply (metadata changes in place), then rerun the startup script on the VM: `sudo google_metadata_script_runner startup`. A component already at its pinned version is skipped. Get the Orca sha256 from the release asset you reviewed: `curl -fsSL <url> | sha256sum`.

## Destroying

```bash
terraform -chdir=infra/orca-poc destroy
```

Removes everything in "What it creates" except the project APIs. Deleting a secret container deletes all its versions. Nothing has `prevent_destroy` or deletion protection; this is a POC. The VM's disk, including Orca state and any cloned repositories, is deleted with it.

## Egress allowlist

### Rules (`orca-poc-fw-policy`, evaluated before any VPC firewall rule)

| Priority | Direction | Action | Match |
| --- | --- | --- | --- |
| 1000 | Ingress | allow | From 35.235.240.0/20 (IAP TCP forwarding), tcp:22 and tcp:`orca_port`, to the VM's service account. |
| 65000 | Ingress | deny | Everything else. |
| 1000 | Egress | allow | To 199.36.153.8/30 (`private.googleapis.com`), tcp:443: Secret Manager, Logging, Monitoring, Cloud Storage and any other `*.googleapis.com` via Private Google Access. |
| 1100 | Egress | allow | FQDNs, tcp:443: `api.anthropic.com`; `github.com`, `api.github.com`, `codeload.github.com`, `objects.githubusercontent.com`, `release-assets.githubusercontent.com`; `registry.npmjs.org`; `nodejs.org`; `api.linear.app`; `slack.com`, `api.slack.com`, `wss-primary.slack.com`, `wss-backup.slack.com`. |
| 1150 | Egress | allow | FQDNs, tcp:443, only while `orca_cloud_egress` is true (default): `login.onorca.dev`, `connector.orca.dev`, `connector.onorca.dev` (Orca Cloud sign-in and connector). See "Orca Cloud egress". |
| 1200 | Egress | allow | FQDNs, tcp:80 and 443: `deb.debian.org`, `security.debian.org`, `packages.cloud.google.com` (OS security updates, git install). |
| 65000 | Egress | deny | Everything else (all protocols, 0.0.0.0/0), all logged. |

The metadata server (169.254.169.254: DNS, service account tokens, startup script) is always reachable; Google Cloud firewalls do not filter it.

### How it is enforced

- **FQDN objects in a global network firewall policy** (Cloud NGFW Standard). The policy is attached to `orca-poc-vpc` and the VPC evaluates it **before** VPC firewall rules, so the deny-all at 65000 decides anything not allowed, and the VPC's implied allow-egress rule never applies. Cloud NAT only translates addresses; it does not filter.
- **Google APIs by IP, not FQDN**: a private Cloud DNS zone maps `*.googleapis.com` to the `private.googleapis.com` VIP for this VPC only, and an IP rule allows that /30. Secret Manager, Logging and GCS therefore keep working even if FQDN matching misbehaves. (The `restricted.googleapis.com` VIP is not used: it only serves VPC Service Controls-supported APIs and adds nothing without a VPC-SC perimeter.)
- **No public IP**, OS Login, IAP-only ingress.
- Rule logging is on for every rule: Logs Explorer, `logName="projects/spaces-poc-513618/logs/compute.googleapis.com%2Ffirewall"`, then filter on `jsonPayload.disposition="DENIED"` to find hosts an install or agent needed.

### Residual gaps (be honest)

- FQDN rules match **IP addresses** that Cloud NGFW resolves for each name (refreshed periodically from Cloud DNS). Any other name served from the same IP is reachable too; this matters for shared CDN front ends (GitHub's `*.githubusercontent.com`, Fastly for `deb.debian.org`, Slack's edge). It is not TLS SNI or HTTP Host filtering, and it is not an L7 proxy.
- If a name's addresses change faster than Cloud NGFW refreshes them (GitHub and Slack rotate ranges), a connection can be wrongly denied for a while.
- FQDN objects do not support wildcards, so every Slack websocket host, GitHub asset host or npm tarball host must be listed by name. npm tarballs are on `registry.npmjs.org` today; GitHub raw content (`raw.githubusercontent.com`) and Git LFS hosts are **not** allowed; add them to `firewall.tf` if needed.
- Only three Orca Cloud hosts are allowed (see "Orca Cloud egress"); other model providers and the telemetry or crash-reporting endpoints of Orca or Claude Code are not.
- Anything inside the VM with network access can use the allowed hosts for anything (e.g. push to any GitHub repository the token allows). The allowlist limits where traffic goes, not what it carries; token scope is the control there.
- `*.googleapis.com` is allowed as a whole through the VIP (any Google API the service account can call, including other projects' public GCS buckets). The service account's IAM is the control there.

## Updates and telemetry

What we confirmed from the Orca `v1.4.299` source and by running the same tarball (`orca-server-linux-x64.tar.gz`, sha256 matched) with the service's exact flags and environment:

- **Pinned install is the primary control.** `/opt/orca` is root-owned and only the startup script replaces it, after a sha256 check.
- **The headless server's self-updater does not run without `--supervise`.** In `src/main/orcad/updates/orcad-remote-updater-eligibility.ts` the updater is configured only for a supervisor-owned launch; `orca.service` does not pass `--supervise` (systemd supervises). `orca-ide status --json` reports `remoteUpdateSupport.installMode: "unsupported-headless-serve"`, `automatic: false`.
- **`disableUpdates` in `/etc/orca/managed-policy.json` is real.** It is parsed in `src/shared/orca-profiles/orca-managed-policy.ts` and enforced for hosts in `src/main/runtime/hosts/management/host-update-policy.ts`. With it, status reports `remoteUpdateSupport.reason: "disabled-by-host-policy"` (without it, `"updater-unavailable"`). It is not listed in the public managed-configuration docs page, which documents the same file for `disableTelemetry`.
- **Telemetry**: `ORCA_TELEMETRY_DISABLED=1` and `DO_NOT_TRACK=1` are both read in `src/main/telemetry/consent.ts` and `src/main/observability/index.ts` (they disable uploads; local logs stay), and documented on Orca's telemetry page. `disableTelemetry: true` in the managed policy forces it off as well. The server still writes `[orcad-telemetry]` lines to its own local log/journal.
- **Claude Code** auto-update and non-essential traffic are off via `DISABLE_AUTOUPDATER=1` and `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`.
- **Orca Cloud relay**: until the server is signed in it logs `relay offline`; that line is only the signed-out status of the mobile relay (`src/main/orcad/orcad-relay.ts`), not a failed connection. Sign-in needs `orca_cloud_egress` (default on) and `orca auth login`. `disableTelemetry` and `disableUpdates` do not affect Cloud sign-in or the connector (the policy has `requireSignIn` false, so no sign-in gate applies).

## Features that need Orca Cloud

From Orca's docs (`docs/site/content/docs/bots/connectors.mdx`, `bots/security.mdx`, `remote-servers.mdx`) and CLI help (`orca pair`):

| Feature | Needs Orca Cloud | Source |
| --- | --- | --- |
| Bot connectors for Slack, GitHub and Linear (people mention the bot there), webhooks | Yes. Requests reach the server through Orca Cloud; the server must be signed in (`orca auth login` on the server). Orca Cloud keeps an encrypted Slack configuration token, and some thread text and webhook bodies (up to 7 days). | confirmed (docs) |
| "Who can ask" checks on Slack/GitHub/Linear requests | Yes, enforced by Orca Cloud. | confirmed (docs) |
| Mobile pairing through the relay (`orca pair --mobile --relay`) | Yes, needs `orca auth login`. | confirmed (CLI help) |
| Google connector | No; the server talks to Google directly. Google hosts are not on this allowlist. | confirmed (docs) |
| Server start, `orca-ide pair`, and a client connecting with `--pairing-code` | No. | confirmed (ran the v1.4.299 tarball signed out; it logs `relay offline`) |
| Desktop app over the SSH tunnel, Orca terminals with Claude Code and gh, local bot chat and schedules | Not expected to (docs describe them as local); not tested | unconfirmed |
| Anything else (team policies, hosted triggers beyond the above) | unconfirmed | |

So recreating our Slack/Linear/GitHub-triggered bots *as Orca bot connectors* needs an Orca Cloud sign-in on the server and the Orca Cloud hosts below on the allowlist (on by default via `orca_cloud_egress`; set it false to cut the server off again). Agents run inside Orca terminals can still call Slack, Linear and GitHub directly with the tokens in their environment.

## Orca Cloud egress

Hosts the server itself calls for Orca Cloud (v1.4.299 source; all tcp:443, HTTPS):

| Host | Used for | Source |
| --- | --- | --- |
| `login.onorca.dev` | `orca auth login` device-code sign-in, session refresh, capabilities, and minting the connector token | `src/main/orca-profiles/cloud-auth/profile-cloud-auth-config.ts` (`PRODUCTION_API_BASE_URL`) |
| `connector.orca.dev` | Connector: hello, held long-poll for Slack/GitHub/Linear/webhook requests, acks, events, replies, and the Connect Linear / Connect GitHub / Slack setup calls | `src/main/connector-cloud/connector-origin.ts`, `src/shared/connectors/connector-cloud-paths.ts` |
| `connector.onorca.dev` | Older name of the same connector | comment in `connector-origin.ts` |

Not allowed, on purpose: `share.onorca.dev` (artifact sharing), `push.onorca.dev` (mobile push), `relay.onorca.dev` and `*.relay.onorca.dev` (mobile relay; used only with `orca pair --mobile --relay`), `orca.dev` (feedback, plugin catalog), `oidc.orca.dev` (cloud projects), PostHog and update hosts. The connector is plain HTTPS long polling (`/v1/connector/poll`); there is no websocket requirement. A hello answer may offer an optional "wake" websocket whose host the cloud picks (`wss` only, `src/main/connector-cloud/connector-wake-channel.ts`); if it is denied the server keeps long-polling, so events still arrive. Sign-in pages (`auth.onorca.dev`) and the connector OAuth pages are opened in Tristan's browser, not by the server.

`login.onorca.dev`, `connector.orca.dev`, `connector.onorca.dev`, `relay.onorca.dev` and `push.onorca.dev` all resolved to one address (35.190.38.250) when checked, so because FQDN rules match addresses, allowing the three also lets the server reach the other onorca.dev names on that address.

## Unconfirmed

Things we could not verify without running on GCP:

- That the `debian-cloud/debian-12` image still ships `gcloud` (the secret loader uses it; it writes an empty `secrets.env` and logs if `gcloud` is missing).
- That the Debian image's apt sources are only `deb.debian.org`, `security.debian.org` and `packages.cloud.google.com`. If `apt-get` fails, check `/etc/apt/sources.list.d` and add the host.
- Whether the headless server or Claude Code contacts any other host during normal use (e.g. Orca's GitHub release API checks, agent CLI update checks, crash reporting). The deny-all blocks such calls; look for denials in the firewall logs. Our local test run had unrestricted egress, so it says nothing about this.
- That Cloud NGFW FQDN matching works for every host above on the first boot (each FQDN must resolve; a name that does not resolve is simply never matched).
- Behaviour of `--supervise`-only features (terminal daemon survival across orcad restarts is reported as "yes" by the server, but `systemctl restart orca` stops the whole control group, including terminals and agents, which is intended for the kill switch).
- The `--project-root` flag only names the project directory; the Orca source requires it only with `--recipe-json`. Repositories are cloned by the operator or agents into `/var/lib/orca/workspace`.
- Whether `ORCA_BACKGROUND_LAUNCH=1` has any effect on the Linux headless server (in the source it controls hidden desktop windows); it is set because Orca's own server smoke test sets it.
