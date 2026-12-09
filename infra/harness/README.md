# AI Agent Harness: infrastructure

Terraform for the harness described in `grokbot/plans/ai-agent-harness.md`. This folder holds the foundation (ticket T1, Linear ENG-2), the network (T2, Linear ENG-3), the hardened task image (T3, Linear ENG-4) and the per-developer Anthropic key secrets (T4, ENG-5). Later tickets add the task VMs and proxy.

Steps done by hand, such as creating the GitHub App and protecting `main` (T7, ENG-7) and the Anthropic Console setup (T4, ENG-5), are in `RUNBOOK.md`.


## Files

One Terraform root module, split by area. Splitting or moving blocks between these files does not change any resource address.

| File | Contents |
| --- | --- |
| `versions.tf` | Terraform and provider versions, the partial `gcs` backend, the `google` provider. |
| `variables.tf` | Input variables (`project_id`, `region`, `firestore_database_id`, `task_subnet_cidr`, `proxy_subnet_cidr`, `proxy_ports`, `image_build_subnet_cidr`, `github_repository`, `anthropic_key_people`). |
| `outputs.tf` | Outputs: bucket names, Firestore database, secret IDs (including `anthropic_key_secret_ids`), service account emails, network and subnet names, the proxy's static NAT IP, the image CI's Workload Identity provider and service account, the build subnet. |
| `apis.tf` | Project services (`google_project_service.this`). |
| `storage.tf` | Session-state and logs buckets. |
| `firestore.tf` | The harness Firestore database. |
| `secrets.tf` | Secret Manager containers and the proxy's per-secret `secretAccessor` bindings. |
| `anthropic.tf` | One `anthropic-key-<person>` secret per developer, the proxy's per-secret `secretAccessor` on each, and each developer's `secretVersionAdder` on their own (T4). |
| `developers.auto.tfvars` | The committed developer list, `anthropic_key_people` (slug => `user:<Google account>`). Changes go through a PR. |
| `iam.tf` | Service accounts (`harness-proxy`, `harness-task-vm`). |
| `network.tf` | The `harness` VPC and its two subnets with flow logs, the private `googleapis.com` DNS zone, firewall rules, the Cloud Router, Cloud NAT and its static IP. |
| `image.tf` | Hardened image (T3): build subnet with its own router and NAT, builder and test-VM firewall rules, `harness-image-builder` and `harness-image-ci` service accounts, the CI custom role, Workload Identity Federation for GitHub Actions. |
| `anthropic.tf` | Per-developer Anthropic key secrets (T4) and their IAM. |
| `backend.hcl.example`, `terraform.tfvars.example` | Templates for the git-ignored `backend.hcl` and `terraform.tfvars`. (`developers.auto.tfvars` is the one tracked `*.auto.tfvars`.) |
| `scripts/` | Post-apply checks: `check-state.sh`, `check-iam.sh`, `check-quotas.sh`, `check-network.sh`, `check-workspace.sh`; GitHub App guardrail check `check-github.sh`; and `add-anthropic-key.sh`. |
| `test/` | Offline tests: `check-github.test.sh` with its GitHub mock `mock_github.py`; `anthropic.tftest.hcl` (mocked provider), `check-anthropic-scripts.sh` (stubbed `gcloud` and `curl`), `check-iam-anthropic.sh` (`check-iam.sh` against fixture policies). |
| `RUNBOOK.md` | Steps done by hand: GitHub App and `main` protection; building and checking the image; Console organization, per-developer workspaces and spend limits, adding and checking keys, offboarding. |

The image itself (source, `build-image.sh`, `check-image.sh`, `kill_all` and its test) is in `images/harness-task/` at the repository root; `.github/workflows/harness-image.yml` rebuilds it on main.


## What T1 creates

All in project `spaces-poc-513618` by default (`var.project_id`).

| Resource | Name | Notes |
| --- | --- | --- |
| Project APIs | Cloud Resource Manager, Compute Engine, Firestore, IAM, Secret Manager, Cloud Storage | `disable_on_destroy = false`. Compute Engine is enabled so `scripts/check-quotas.sh` can read quotas. |
| GCS bucket | `<project>-harness-session-state` | Saved session state. Object versioning on; noncurrent versions are deleted after 7 days. The 30-day lifecycle is added by T9. `prevent_destroy`. |
| GCS bucket | `<project>-harness-logs` | Logs. Retention is an open question in the plan. `prevent_destroy`. |
| Firestore database | `harness` (`var.firestore_database_id`), Native mode | Session locks, ticket locks and ticket records. Delete protection and point-in-time recovery on. |
| Secret Manager secrets | `harness-github-app-private-key`, `harness-linear-api-key` | Containers only. No versions and no values in code or state. |
| Secret Manager secrets (T4, `anthropic.tf`) | `anthropic-key-<person>`, one per entry in `developers.auto.tfvars` | Containers only. Each developer adds their own key and holds `secretVersionAdder` on their own secret only, with no read access; see `RUNBOOK.md`. |
| Service account | `harness-proxy` | `roles/secretmanager.secretAccessor` on each of those secrets, granted per secret, nothing else. |
| Service account | `harness-task-vm` | No roles. Must never hold `secretAccessor`. |

Both buckets use uniform bucket-level access and enforced public access prevention. Later tickets grant each service account only the bucket, Firestore or logging access its own component needs.

## What T2 creates

The proxy is the only egress path for task VMs. Task VMs get no external IP and reach only the proxy subnet (on `var.proxy_ports`) and Google APIs through Private Google Access. Only the proxy subnet is NATed. Firewall rules target the `harness-task-vm` and `harness-proxy` service accounts rather than network tags, because running a VM as a service account needs `iam.serviceAccountUser` on it, while anyone who can edit a VM can change its tags.

| Resource | Name | Notes |
| --- | --- | --- |
| Project APIs | Cloud DNS, Identity-Aware Proxy, Cloud Logging | Added to `apis.tf` for the DNS zone, IAP SSH, and reading flow and firewall logs. |
| VPC | `harness` | Custom mode, no auto subnets. Not the `default` network. |
| Subnet | `harness-tasks` (`10.20.0.0/22`) | Task VMs. Private Google Access on. VPC flow logs on (5 s aggregation, sampling 1.0, all metadata). No NAT. |
| Subnet | `harness-proxy` (`10.20.8.0/26`) | The proxy (T6). Private Google Access and flow logs as above. The only NATed subnet. |
| Private DNS zone | `harness-googleapis` (`googleapis.com.`) | `*.googleapis.com` resolves to `private.googleapis.com` (`199.36.153.8/30`) inside the VPC, so Google API traffic uses the one range task VMs may reach. |
| Route | `harness-private-google-apis` | `199.36.153.8/30` through the default internet gateway, so Private Google Access does not depend on the default route. |
| Firewall, egress | `harness-task-deny-all-egress` | Task VMs: deny all, priority 65000, firewall logging on. |
| Firewall, egress | `harness-task-allow-proxy-egress` | Task VMs: allow TCP `var.proxy_ports` (default `3128`) to the proxy subnet. |
| Firewall, egress | `harness-task-allow-google-apis-egress` | Task VMs: allow TCP 443 to `199.36.153.8/30`. |
| Firewall, ingress | `harness-proxy-allow-from-tasks` | Proxy: allow TCP `var.proxy_ports` from the task-VM service account. |
| Firewall, ingress | `harness-allow-iap-ssh` | Every VM in the network: TCP 22 from `35.235.240.0/20` (IAP) only. IAP also requires `roles/iap.tunnelResourceAccessor`. All other ingress hits the VPC's implied deny. |
| Static IP | `harness-proxy-nat` | Regional external address. The proxy's internet egress leaves from it (output `proxy_nat_ip`). |
| Cloud Router and NAT | `harness-router`, `harness-proxy-nat` | NAT for `harness-proxy` only, manual IP `harness-proxy-nat`. Dynamic port allocation (1024 to 65536 ports per VM), because one proxy carries every task's connections. NAT error logging on. |

The metadata server (`169.254.169.254`, including DNS) is always reachable from a VM and is not affected by firewall rules. Task VMs themselves are created by T5; until then `scripts/check-network.sh` creates a throwaway one.

## What T3 (hardened image) creates

Defined in `image.tf`. The build subnet sits on ENG-3's `harness` network (`network.tf`); `image.tf` references `google_compute_network.harness.id`, so Terraform creates the network first.

| Resource | Name | Notes |
| --- | --- | --- |
| Project APIs | IAM Service Account Credentials, Security Token Service, IAP | Workload Identity Federation; IAP SSH for `images/harness-task/scripts/check-image.sh`. |
| Subnet | `harness-image-build`, `10.20.9.0/28` (`var.image_build_subnet_cidr`) | On the `harness` network, clear of ENG-3's task (`10.20.0.0/22`) and proxy (`10.20.8.0/26`) ranges. Private Google Access on. Holds the builder VM and the test VM only. |
| Cloud Router + NAT | `harness-image-build-router`, `harness-image-build-nat` | NAT for the build subnet only (automatic IPs), so the builder, which has no external IP, reaches apt, nodejs.org and npm. ENG-3's proxy NAT stays proxy-only. |
| Firewall | `harness-image-builder-allow-egress` | Egress tcp:80,443 for tag `harness-image-builder`. ENG-3's deny-all-egress targets the `harness-task-vm` service account, which the builder does not use. |
| Firewall | `harness-image-test-allow-iap-ssh` | Ingress tcp:22 from IAP (`35.235.240.0/20`) to tag `harness-image-test` only. |
| Service account | `harness-image-builder` | Runs the builder VM. No roles; the VM gets no OAuth scopes. It reports through guest attributes and the serial console. |
| Service account | `harness-image-ci` | Used by the image workflow. Custom role `harnessImageCi` (create, poll, stop and delete a VM; create an image; no image delete, no network or firewall admin), `roles/iam.serviceAccountUser` on `harness-image-builder` only, `roles/compute.networkUser` on the build subnet only. |
| Workload Identity pool + provider | `harness-github` / `github` | GitHub Actions OIDC. The provider accepts tokens from `tristan-secord/grokbot-demo` only (`var.github_repository`); `roles/iam.workloadIdentityUser` on `harness-image-ci` is granted only to runs on `refs/heads/main`. No service account keys. |

### The image

The image source, its build and check scripts, and the task-unit contract live in [`images/harness-task/`](../../images/harness-task/README.md). This folder holds only its Terraform (`image.tf`).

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
terraform -chdir=infra/harness test -test-directory=test   # mocked provider; Terraform 1.11+
infra/harness/test/check-anthropic-scripts.sh             # stubbed gcloud and curl
infra/harness/test/check-iam-anthropic.sh                 # check-iam.sh against fixture IAM policies
shellcheck -x infra/harness/scripts/*.sh infra/harness/test/*.sh
```

The image's own checks (shellcheck, `kill-all.test.sh`) are in `images/harness-task/README.md`.

## Plan and apply (human, with credentials)

```bash
terraform -chdir=infra/harness init -backend-config=backend.hcl
terraform -chdir=infra/harness plan -out=tfplan
```

On a clean project the plan shows only creates: the APIs, two buckets, the Firestore database, 2 + N `google_secret_manager_secret` resources (N = number of developers in `developers.auto.tfvars`), two service accounts and 2 + 2N `google_secret_manager_secret_iam_member` bindings (proxy accessor on every secret, plus each developer's versionAdder on their own). It must show no `google_secret_manager_secret_version`. The T2 network and T3 image resources come on top (see below and RUNBOOK.md, "Hardened image").

On a project where T1 is already applied, the T2 plan shows only creates: three `google_project_service` (dns, iap, logging), the `harness` network, two subnetworks, one route, the DNS zone and two record sets, five firewall rules, one address, one router and one router NAT. Nothing is changed or destroyed.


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

   Lists every `harness-*` service account's roles (project-level and on each harness secret). Exits non-zero if any of them holds Owner, Editor or Viewer, if anyone other than `harness-proxy` holds `secretAccessor` (project-wide or on a harness secret), if the proxy lacks it on any harness secret (the two fixed ones and every `anthropic-key-*` secret), or if `harness-task-vm` holds it. For the `anthropic-key-*` secrets it also reads `developers.auto.tfvars` and fails unless the secrets match the list one to one, each secret has exactly the proxy's `secretAccessor` and its own developer's `secretVersionAdder`, and no listed developer holds anything on another harness secret or any `roles/secretmanager.*` role project-wide. Bindings inherited from a folder or organization are not inspected.

3. **Quotas against the 100-VM cap:**

   ```bash
   infra/harness/scripts/check-quotas.sh us-central1 [PROJECT_ID]
   ```

   Prints CPU, instance, disk and address quotas with the headroom per VM at 100 concurrent VMs. It does not pick a machine type. Record the output under Open Question 8 in the plan.

4. **Network (T2):**

   ```bash
   infra/harness/scripts/check-network.sh [PROJECT_ID]
   ```

   Run from a workstation. It creates two throwaway `e2-small` Debian 12 VMs in `us-central1-a`, both with no external IP: a task VM in `harness-tasks` running as `harness-task-vm`, and a VM in `harness-proxy` with no service account standing in for the proxy. It deletes both on exit, including on failure. It checks that neither VM has an external IP; that flow logs and Private Google Access are on for both subnets; that no ingress rule opens port 22 to anything but `35.235.240.0/20` and the NAT IP refuses port 22; that `gcloud compute ssh --tunnel-through-iap` reaches both VMs; that on the task VM, with no proxy configured, `*.googleapis.com` resolves to `private.googleapis.com` and answers while direct connections to `api.anthropic.com`, `github.com`, `webhook.site`, `registry.npmjs.org`, `api.linear.app`, `example.com`, `1.1.1.1:443` and `8.8.8.8:53` fail; that the proxy-subnet VM's egress IP (from `api.ipify.org`) is the static NAT IP; and that VPC flow logs and firewall logs record the task VM's attempts to the blocked addresses. Logs can take a few minutes, so it waits up to `LOG_WAIT` seconds (default 600). It needs permission to create VMs, act as `harness-task-vm`, use IAP TCP forwarding and read logs; project Owner has all four. Overrides: `ZONE`, `MACHINE_TYPE`, `KEEP_VMS=1` to keep the VMs, `TASK_VM=<name>` to probe an existing task VM (not deleted). On an existing task VM, the probe alone is:

   ```bash
   gcloud compute ssh VM --zone ZONE --tunnel-through-iap \
     --command 'bash -s -- probe' < infra/harness/scripts/check-network.sh
   ```

5. **Secret values (Tristan, by hand).** Add each value as a version of its container. Read from a file or stdin so the value never appears in shell history, code or Terraform:

   ```bash
   gcloud secrets versions add harness-github-app-private-key --project spaces-poc-513618 --data-file=/path/to/private-key.pem
   gcloud secrets versions add harness-linear-api-key         --project spaces-poc-513618 --data-file=-
   ```

   Anthropic keys are per developer: each developer adds their own with `scripts/add-anthropic-key.sh <person>`, and `scripts/check-workspace.sh <person>` tests it. See `RUNBOOK.md`.

   Terraform does not track versions, so a later `terraform plan` still shows no changes.

## Destroying

Both buckets have `lifecycle { prevent_destroy = true }`, so any plan that would destroy or replace them (including `terraform destroy`) fails with an error. Removing a bucket means deleting that block in a reviewed change first. They also have `force_destroy = false`, so even then the delete fails while the bucket holds objects (on the session-state bucket that includes noncurrent versions). The Firestore database keeps the provider's default `deletion_policy = "ABANDON"` and has delete protection on, so `destroy` only removes it from state and the database and its documents stay in the project. Disabling APIs on destroy is off.
