# AI Agent Harness: infrastructure

Terraform for the harness described in `grokbot/plans/ai-agent-harness.md`. This folder currently holds the foundation (ticket T1, Linear ENG-2) and the hardened task image (T3, Linear ENG-4). Later tickets add the network, task VMs and proxy.

Steps done by hand, such as creating the GitHub App and protecting `main` (T7, ENG-7), are in `RUNBOOK.md`.

## Files

One Terraform root module, split by area. Splitting or moving blocks between these files does not change any resource address.

| File | Contents |
| --- | --- |
| `versions.tf` | Terraform and provider versions, the partial `gcs` backend, the `google` provider. |
| `variables.tf` | Input variables (`project_id`, `region`, `firestore_database_id`, `image_build_network`, `image_build_subnet_cidr`, `github_repository`). |
| `outputs.tf` | Outputs: bucket names, Firestore database, secret IDs, service account emails, the image CI's Workload Identity provider and service account, the build subnet. |
| `apis.tf` | Project services (`google_project_service.this`). |
| `storage.tf` | Session-state and logs buckets. |
| `firestore.tf` | The harness Firestore database. |
| `secrets.tf` | Secret Manager containers and the proxy's per-secret `secretAccessor` bindings. |
| `iam.tf` | Service accounts (`harness-proxy`, `harness-task-vm`). |
| `image.tf` | Hardened image (T3): build subnet with its own router and NAT, builder and test-VM firewall rules, `harness-image-builder` and `harness-image-ci` service accounts, the CI custom role, Workload Identity Federation for GitHub Actions. |
| `image/` | Image source, copied onto the builder VM: `versions.env` (pinned Node.js and Claude Code), `startup.sh` (builder startup script), `provision.sh` (runs once on the builder), `files/` (baked files: `/opt/harness/bin/kill_all`, `/etc/claude-code/managed-settings.json`, an apt config turning off periodic updates). |
| `backend.hcl.example`, `terraform.tfvars.example` | Templates for the git-ignored `backend.hcl` and `terraform.tfvars`. |
| `scripts/` | Post-apply checks: `check-state.sh`, `check-iam.sh`, `check-quotas.sh`; GitHub App guardrail check `check-github.sh`; image build and check `build-image.sh`, `check-image.sh` (with `check-image-vm.sh`, the part that runs on the test VM). |
| `test/` | Offline tests for the scripts (`check-github.test.sh` with its GitHub mock `mock_github.py`; `kill-all.test.sh`). |
| `RUNBOOK.md` | Steps done by hand (GitHub App and `main` protection; building and checking the image). |

`.github/workflows/harness-image.yml` (repository root) rebuilds the image on main.

## What T1 creates

All in project `spaces-poc-513618` by default (`var.project_id`).

| Resource | Name | Notes |
| --- | --- | --- |
| Project APIs | Cloud Resource Manager, Compute Engine, Firestore, IAM, Secret Manager, Cloud Storage | `disable_on_destroy = false`. Compute Engine is enabled so `scripts/check-quotas.sh` can read quotas. |
| GCS bucket | `<project>-harness-session-state` | Saved session state. Object versioning on; noncurrent versions are deleted after 7 days. The 30-day lifecycle is added by T9. `prevent_destroy`. |
| GCS bucket | `<project>-harness-logs` | Logs. Retention is an open question in the plan. `prevent_destroy`. |
| Firestore database | `harness` (`var.firestore_database_id`), Native mode | Session locks, ticket locks and ticket records. Delete protection and point-in-time recovery on. |
| Secret Manager secrets | `harness-github-app-private-key`, `harness-anthropic-api-key`, `harness-linear-api-key` | Containers only. No versions and no values in code or state. |
| Service account | `harness-proxy` | `roles/secretmanager.secretAccessor` on each of the three secrets, nothing else. |
| Service account | `harness-task-vm` | No roles. Must never hold `secretAccessor`. |

Both buckets use uniform bucket-level access and enforced public access prevention. Later tickets grant each service account only the bucket, Firestore or logging access its own component needs.

## What T3 (hardened image) creates

Defined in `image.tf`. The network itself comes from ENG-3 (PR #32, `network.tf`), which is **not merged yet**: `image.tf` refers to the network by name (`var.image_build_network`, default `harness`) so `terraform validate` and `plan` work on `main` today, but applying the subnet, router, NAT and firewall rules, and running a real build, wait until ENG-3 is merged and applied. After ENG-3 merges, `local.image_build_network_id` should become `google_compute_network.harness.id` (TODO in `image.tf`).

| Resource | Name | Notes |
| --- | --- | --- |
| Project APIs | IAM Service Account Credentials, Security Token Service, IAP | Workload Identity Federation; IAP SSH for `check-image.sh`. (ENG-3 also adds IAP; drop the duplicate when rebasing.) |
| Subnet | `harness-image-build`, `10.20.9.0/28` (`var.image_build_subnet_cidr`) | On the `harness` network, clear of ENG-3's task (`10.20.0.0/22`) and proxy (`10.20.8.0/26`) ranges. Private Google Access on. Holds the builder VM and the test VM only. |
| Cloud Router + NAT | `harness-image-build-router`, `harness-image-build-nat` | NAT for the build subnet only (automatic IPs), so the builder, which has no external IP, reaches apt, nodejs.org and npm. ENG-3's proxy NAT stays proxy-only. |
| Firewall | `harness-image-builder-allow-egress` | Egress tcp:80,443 for tag `harness-image-builder`. ENG-3's deny-all-egress targets the `harness-task-vm` service account, which the builder does not use. |
| Firewall | `harness-image-test-allow-iap-ssh` | Ingress tcp:22 from IAP (`35.235.240.0/20`) to tag `harness-image-test` only. |
| Service account | `harness-image-builder` | Runs the builder VM. No roles; the VM gets no OAuth scopes. It reports through guest attributes and the serial console. |
| Service account | `harness-image-ci` | Used by the image workflow. Custom role `harnessImageCi` (create, poll, stop and delete a VM; create an image; no image delete, no network or firewall admin), `roles/iam.serviceAccountUser` on `harness-image-builder` only, `roles/compute.networkUser` on the build subnet only. |
| Workload Identity pool + provider | `harness-github` / `github` | GitHub Actions OIDC. The provider accepts tokens from `tristan-secord/grokbot-demo` only (`var.github_repository`); `roles/iam.workloadIdentityUser` on `harness-image-ci` is granted only to runs on `refs/heads/main`. No service account keys. |

### The image

`scripts/build-image.sh` boots a builder VM (`e2-standard-4`, `us-central1-a`, Debian 13 from `debian-cloud`, Shielded VM, no external IP, build subnet, tag `harness-image-builder`). Its startup script (`image/startup.sh`) unpacks `image/` from instance metadata and runs `image/provision.sh`, then sets guest attribute `harness-build/status` to `done` or `failed`. The script waits for it, stops the VM, creates image `harness-task-<UTC timestamp>-<git sha>` in family `harness-task` from the boot disk with guest OS features `UEFI_COMPATIBLE` (Shielded VM), `VIRTIO_SCSI_MULTIQUEUE` and `GVNIC`, and deletes the VM (also on failure). No SSH.

What `provision.sh` bakes:

- `apt-get update && apt-get upgrade -y`, once, at build time. **No automatic or scheduled patching** (Tristan's decision for ENG-4): `unattended-upgrades` is purged, `apt-daily` and `apt-daily-upgrade` timers are disabled and masked, and `/etc/apt/apt.conf.d/99harness-no-auto-upgrades` sets the APT periodic options to 0. Patches arrive only by rebuilding the image.
- `git`, `curl`, `ca-certificates`, `xz-utils`.
- Node.js `22.23.5` from the official tarball, SHA-256 checked (`image/versions.env`), in `/opt/node-v22.23.5`, linked into `/usr/local/bin`.
- Claude Code `@anthropic-ai/claude-code@2.1.337` (npm global, `/usr/local/bin/claude`); the build fails if `claude --version` reports another version.
- `/etc/claude-code/managed-settings.json` (root, 0644; directory 0755) with `env`: `CLAUDE_CODE_ENABLE_TELEMETRY=0`, `DISABLE_TELEMETRY=1`, `DISABLE_ERROR_REPORTING=1`, `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`, `DISABLE_AUTOUPDATER=1`, `DISABLE_UPDATES=1`. Managed settings cannot be overridden by user or project settings, so metrics logging and auto-update stay off. `CLAUDE_CODE_ENABLE_TELEMETRY=0` is the default and is set to be explicit.
- User `agent` (non-root, no sudo).
- `/opt/harness/bin` (root, 0755) containing only `kill_all` (root, 0755). Later tickets add their harness scripts there.
- The machine id is cleared so each VM gets its own.

### Task units (contract for later tickets)

Every task runs as `agent` in its own transient systemd service, so the service's cgroup holds every process the task starts, including background and double-forked ones:

```bash
systemd-run --unit=harness-task-<id> --uid=agent --gid=agent \
  --property=KillMode=control-group --working-directory=/home/agent \
  -- <command> [args...]
```

`<id>` is `[A-Za-z0-9_-]+` (for example the ticket id plus a run counter). The unit is `harness-task-<id>.service`. Do not start agent processes any other way (no `--user` units, no lingering, no SSH sessions as `agent`): `kill_all` only sees task units.

`/opt/harness/bin/kill_all [<id>...]` (root; no arguments means every `harness-task-*` unit): stops each unit and SIGTERMs every process in its cgroup, SIGKILLs whatever is left after 2 s (`cgroup.kill` plus per-process), then verifies the cgroup is empty. It prints per unit how many processes it found, whether they needed SIGKILL, and any survivors by PID, then a summary line. Exit 0 only if nothing remains, 1 if anything survived, 2 on a usage or environment error. There is no sudoers rule: `agent` cannot run it; the harness calls it as root.

## Prerequisites

- Terraform 1.5 or newer, `gcloud`, `jq`.
- `gcloud auth login` and `gcloud auth application-default login` as a principal that can create the resources above in the project.

## One-time bootstrap: remote state bucket

Terraform state lives in a GCS bucket that Terraform does not manage (it has to exist before `init`). Create it once, with versioning so an earlier state can be recovered:

```bash
PROJECT_ID=spaces-poc-513618
STATE_BUCKET=${PROJECT_ID}-harness-tfstate
REGION=us-central1

gcloud storage buckets create "gs://${STATE_BUCKET}" \
  --project "$PROJECT_ID" --location "$REGION" \
  --uniform-bucket-level-access --public-access-prevention
gcloud storage buckets update "gs://${STATE_BUCKET}" --versioning
```

Then copy the backend example. The copy is git-ignored.

```bash
cd infra/harness
cp backend.hcl.example backend.hcl   # edit bucket if you used another name
```

`region` defaults to `us-central1` (confirmed by Tristan Secord, Dec 7 2026). To override a default, copy `terraform.tfvars.example` to `terraform.tfvars` (git-ignored). The region must be valid for both Cloud Storage and Firestore.

## Checks that run without GCP credentials

```bash
terraform -chdir=infra/harness init -backend=false
terraform -chdir=infra/harness validate
terraform -chdir=infra/harness fmt -check -recursive
shellcheck -x infra/harness/scripts/*.sh infra/harness/image/*.sh infra/harness/image/files/opt/harness/bin/kill_all infra/harness/test/*.sh
infra/harness/test/kill-all.test.sh
```

`kill-all.test.sh` uses a stand-in `systemctl` and fake cgroup directories with real background processes (no systemd needed); `check-image.sh` runs `kill_all` for real on a VM.

## Plan and apply (human, with credentials)

```bash
terraform -chdir=infra/harness init -backend-config=backend.hcl
terraform -chdir=infra/harness plan -out=tfplan
```

On a clean project the plan shows only creates: the APIs, two buckets, the Firestore database, three `google_secret_manager_secret` resources, two service accounts and three `google_secret_manager_secret_iam_member` bindings. It must show no `google_secret_manager_secret_version`. The T3 resources in `image.tf` come on top; apply them only after ENG-3 (see RUNBOOK.md, "Hardened image").

```bash
terraform -chdir=infra/harness apply tfplan
terraform -chdir=infra/harness plan     # expect: No changes.
```

## After apply

1. **State has no secret value:**

   ```bash
   infra/harness/scripts/check-state.sh
   ```

   It runs `terraform state pull` and fails on any secret version resource or `secret_data`/`payload` attribute. It prints resource addresses only.

2. **IAM:**

   ```bash
   infra/harness/scripts/check-iam.sh [PROJECT_ID]
   ```

   Lists every `harness-*` service account's roles (project-level and on each harness secret). Exits non-zero if any of them holds Owner, Editor or Viewer, if anyone other than `harness-proxy` holds `secretAccessor` (project-wide or on a harness secret), if the proxy lacks it on any of the three secrets, or if `harness-task-vm` holds it. Bindings inherited from a folder or organization are not inspected.

3. **Quotas against the 100-VM cap:**

   ```bash
   infra/harness/scripts/check-quotas.sh us-central1 [PROJECT_ID]
   ```

   Prints CPU, instance, disk and address quotas with the headroom per VM at 100 concurrent VMs. It does not pick a machine type. Record the output under Open Question 8 in the plan.

4. **Secret values (Tristan, by hand).** Add each value as a version of its container. Read from a file or stdin so the value never appears in shell history, code or Terraform:

   ```bash
   gcloud secrets versions add harness-github-app-private-key --project spaces-poc-513618 --data-file=/path/to/private-key.pem
   gcloud secrets versions add harness-anthropic-api-key      --project spaces-poc-513618 --data-file=-
   gcloud secrets versions add harness-linear-api-key         --project spaces-poc-513618 --data-file=-
   ```

   Terraform does not track versions, so a later `terraform plan` still shows no changes.

## Destroying

Both buckets have `lifecycle { prevent_destroy = true }`, so any plan that would destroy or replace them (including `terraform destroy`) fails with an error. Removing a bucket means deleting that block in a reviewed change first. They also have `force_destroy = false`, so even then the delete fails while the bucket holds objects (on the session-state bucket that includes noncurrent versions). The Firestore database keeps the provider's default `deletion_policy = "ABANDON"` and has delete protection on, so `destroy` only removes it from state and the database and its documents stay in the project. Disabling APIs on destroy is off.
