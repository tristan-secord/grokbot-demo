# harness-test: current state, rebuild, and optional full destroy

**Status: retired Dec 9, 2026.** The code and Terraform stay in the repo. Only the billable runtime was deleted.

Why retired: the two options now are **Grok Bot + Claude Managed Agents** (no VM for us to run) and **Orca in our own infrastructure**. A VM harness for Claude Code sessions is neither.

## Current state (Dec 9, 2026)

| Item | State | Cost a month |
| --- | --- | --- |
| `infra/harness/` Terraform, scripts, runbooks; PR branches ENG-3, ENG-4, ENG-5 | **Kept** in the repo | $0 |
| VMs `harness-test-vm`, `cma-worker-vm` and their 30 GB boot disks | **Deleted** Dec 9, 2026, 9:56 AM ET | was ~$4.20 (disks; VMs were stopped) |
| Terraform resources: 2 empty buckets, Firestore `harness`, 5 harness secrets, 3 service accounts, APIs | **Kept**, applied | ~$0.12 (2 active secret versions at $0.06; empty buckets and Firestore ~$0) |
| `cma-*` firewall rules | Kept | $0 |
| Anthropic Managed Agents test objects | Kept, idle | $0 while idle |

No harness snapshots, reserved IPs, load balancers, NAT or images exist. The VMs only had ephemeral IPs.

To stop all billing for good, use the appendix "Full destroy". It is optional.

## Hard rules for any cleanup

- GCP project `spaces-poc-513618` is **shared** with devspaces and Orca. Delete by exact name only, never by project, network or label.
- The state bucket `spaces-poc-513618-harness-tfstate` is **shared with Orca** (`infra/orca-poc/default.tfstate`). **Never delete the bucket.** Delete only the `infra/harness/` objects in it.
- Do not touch the `default` network, the default Compute service account, or the `nat-auto-ip-*` addresses (devspaces and Orca use them).
- Agents never run the destroy. Tristan does.

## What it was

| Piece | What | Ticket |
| --- | --- | --- |
| Foundation | Terraform in `infra/harness/`: APIs, 2 buckets, Firestore, 3 secrets, 2 service accounts | ENG-2, ENG-22 |
| GitHub guardrails | GitHub App runbook, protection on `main`, `check-github.sh` | ENG-7 |
| Network, image, Anthropic keys | Written and reviewed, **never merged, never applied** | ENG-3 (#32), ENG-4 (#27), ENG-5 (#29) |
| Early POC VMs | `harness-test-vm` and `cma-worker-vm`, made by hand with gcloud, not Terraform | Dec 7 tests |
| Managed Agents tests | Environments, agents, vault, sessions in Anthropic | Dec 7 tests |

Rebuild source: `infra/harness/` on `main` (ENG-2, 22, 7) plus the three unmerged PR branches. **Keep those branches.**

## Inventory

Checked Dec 9, 2026 with read-only commands. "Plan" = `terraform plan -destroy` on `main`.

### A. Terraform-managed (17 resources, state `infra/harness/default.tfstate`)

| Group | Count | Addresses | Destroy gotcha |
| --- | --- | --- | --- |
| Buckets | 2 | `google_storage_bucket.session_state`, `.logs` | `prevent_destroy = true` blocks the plan. Both are empty today. |
| Firestore | 1 | `google_firestore_database.harness` | `deletion_policy = ABANDON` and delete protection on: Terraform only drops it from state. Delete it with gcloud. |
| Secrets | 3 | `google_secret_manager_secret.this["anthropic_api_key" / "github_app_private_key" / "linear_api_key"]` | `github_app_private_key` holds 1 version (the App key). Delete removes it. |
| Secret IAM | 3 | `google_secret_manager_secret_iam_member.proxy_accessor[...]` | None. |
| Service accounts | 2 | `google_service_account.proxy`, `.task_vm` | None. No project-level roles. |
| Project APIs | 6 | `google_project_service.this[...]` (resourcemanager, compute, firestore, iam, secretmanager, storage) | `disable_on_destroy = false`: leaves them **enabled** (Orca and devspaces use them). |

Plan result: `0 to add, 0 to change, 17 to destroy` once `prevent_destroy` is off; with it on, the plan errors on the 2 buckets.

### B. Out of band (not in Terraform)

| Item | Name | Owner | In destroy? |
| --- | --- | --- | --- |
| VM + boot disk | `harness-test-vm` | harness | **Deleted Dec 9, 2026.** Its metadata held an Anthropic key, a Claude OAuth token and a GitHub token: revoke them. |
| VM + boot disk | `cma-worker-vm` | harness (self-hosted worker POC) | **Deleted Dec 9, 2026** |
| Service account | `cma-worker@` | harness | Yes |
| Firewall rules | `cma-allow-anthropic`, `cma-allow-github`, `cma-allow-googleapis-private`, `cma-allow-npm`, `cma-deny-all-egress` (network `default`, tag `cma-worker`) | harness | Yes |
| Secrets | `cma-harness-env-key`, `harness-gh-token` (label `purpose=harness-test`) | harness | Yes |
| State objects | `gs://spaces-poc-513618-harness-tfstate/infra/harness/*` | harness | Yes, objects only |
| Anthropic: harness POC | envs `harness-test-limited`, `harness-drill-open-webhook`, `harness-selfhosted-poc`; agent `harness-test-coder`; vault `harness-test GitHub`; 9 sessions (5 `harness B-*`, 4 `drill *`) | harness | Optional, Tristan decides |
| GitHub | PRs #7 to #22 and their branches (`claude/tri-*`, `harness/c-*`, `cursor/harness-a-*`), branch `harness-test`, the ENG-7 GitHub App | harness | Optional, by hand |
| Keys and tokens | Anthropic API key used by the POC, Claude Pro OAuth token, GitHub PAT | harness | **Revoke by hand**: deleting a VM does not invalidate them |
| Box folders | `agent-harness-sandbox-prep`, `eng2-plan`, `eng22-plan`, `eng4-push`, `eng4-push-work`, `eng7-zero`, `harness-plan`, `harness-migration-doc`, `harness-eval-notes`, `tf-compare` | harness | Yes, after the PR is merged |
| Linear | ENG-2 to ENG-23 | harness | Leave alone; Tristan closes them |

Not in GCP, confirmed empty: custom images, image families, Artifact Registry repos, snapshots, instance templates, harness firewall rules, harness routers or NAT, GitHub Actions secrets and variables (the only workflow is `ci.yml`).

### C. Shared or unclear: do NOT delete

| Item | Why |
| --- | --- |
| Project `spaces-poc-513618` | Shared with devspaces and Orca. |
| State bucket `spaces-poc-513618-harness-tfstate` | Holds Orca's state too. |
| `default` network, default Compute SA, `nat-auto-ip-*` | Used by devspaces and Orca. |
| `orca-*` secrets, VPC, VM, `orca-poc-vm@` | Orca. |
| `devspaces-*`, `gke-*`, `spaces-poc-*` | devspaces. |
| Anthropic agents `ai-harness-gh-api-push`, `ai-harness-eng4`, `ai-harness-eng7` and their envs `eng4-hardened-image`, `eng7-zero-approvals` and 3 `ENG-*` sessions | **Unclear.** They belong to the Managed Agents path, which is the option we are keeping. Archiving an agent is permanent. |
| Protection on `main`, `ci.yml`, `CODEOWNERS` | The repo still uses them. |
| ENG-7 GitHub App | **Unclear.** The Managed Agents path may reuse it. Keep until that is decided. |

## Appendix: full destroy (optional)

Only if we want every harness resource gone. Not needed to stop billing. Run as Tristan. Stop on any surprise.

**Before you start**

1. `gcloud config list` shows project `spaces-poc-513618` and your account.
2. Make sure nobody needs the harness data (buckets are empty today).

**Part 1: Terraform (the 17 resources)**

3. Init against the harness state:

   ```bash
   cd infra/harness
   cp backend.hcl.example backend.hcl
   terraform init -backend-config=backend.hcl
   ```

4. Turn off `prevent_destroy` **locally, do not commit**:

   ```bash
   sed -i 's/prevent_destroy = true/prevent_destroy = false/' storage.tf
   ```

5. Plan and read it. Expect `17 to destroy`, only the addresses in table A:

   ```bash
   terraform plan -destroy -out=destroy.tfplan
   ```

6. Apply it:

   ```bash
   terraform apply destroy.tfplan
   ```

7. Put the file back and delete the plan: `git checkout storage.tf && rm destroy.tfplan`.

**Part 2: Firestore** (Terraform only forgot it)

8. Turn off protection, then delete:

   ```bash
   gcloud firestore databases update --database=harness --no-delete-protection --project spaces-poc-513618
   gcloud firestore databases delete --database=harness --project spaces-poc-513618
   ```

**Part 3: out-of-band GCP**

9. VMs: already deleted Dec 9, 2026. Nothing to do.

10. Firewall rules, then the service account, then the two secrets:

    ```bash
    gcloud compute firewall-rules delete cma-allow-anthropic cma-allow-github cma-allow-googleapis-private cma-allow-npm cma-deny-all-egress --project spaces-poc-513618
    gcloud iam service-accounts delete cma-worker@spaces-poc-513618.iam.gserviceaccount.com --project spaces-poc-513618
    gcloud secrets delete cma-harness-env-key --project spaces-poc-513618
    gcloud secrets delete harness-gh-token --project spaces-poc-513618
    ```

11. Harness state objects only. **Not the bucket.**

    ```bash
    gcloud storage rm --all-versions "gs://spaces-poc-513618-harness-tfstate/infra/harness/**"
    ```

    Check `gcloud storage ls gs://spaces-poc-513618-harness-tfstate/infra/` still shows `orca-poc/`.

**Part 4: by hand (no commands from an agent)**

12. Revoke the POC credentials: the Anthropic API key, the Claude Pro OAuth token and the GitHub PAT used on the VMs.
13. Anthropic POC objects (optional). Archive is permanent for agents; sessions, environments and vaults also have delete. Use `POST /v1/{agents,environments,sessions,vaults}/{id}/archive` for the IDs in table B only.
14. GitHub (optional): close PRs #7 to #22, delete their branches and `harness-test`. Keep the `ENG-3/4/5` branches.
15. Box folders: delete the folders in table B once this PR is merged. Keep `orca-poc`, `zdr-options-research`, `folio-*`.
16. Keep `infra/harness/` in the repo (decision Dec 9, 2026).

## Recreate: ordered steps

Only if we revive it. The code is on `main` (`infra/harness/`) and on the ENG-3, ENG-4, ENG-5 branches.

**Prerequisites**

1. Terraform 1.5 or newer, `gcloud`, `jq`. `gcloud auth login` and `gcloud auth application-default login` as a principal that can create resources in the project (or a fresh project; the plan already assumes a move).
2. State bucket: reuse `spaces-poc-513618-harness-tfstate` (prefix `infra/harness`), or create one. Steps are in `infra/harness/README.md`, "One-time bootstrap".

**Foundation (ENG-2)**

3. `cd infra/harness && cp backend.hcl.example backend.hcl`
4. `terraform init -backend-config=backend.hcl`
5. `terraform plan -out=tfplan`. Expect creates only and **no** `google_secret_manager_secret_version`.
6. `terraform apply tfplan`, then `terraform plan` shows `No changes`.
7. `scripts/check-state.sh`, `scripts/check-iam.sh`, `scripts/check-quotas.sh us-central1`.

**Secrets (scripts only, never Terraform or chat)**

8. GitHub App key: follow `infra/harness/RUNBOOK.md` steps 1 to 5 (`gcloud secrets versions add ... --data-file`, then `scripts/check-github.sh`).
9. Anthropic keys: merge PR #29 (ENG-5), then run `scripts/add-anthropic-key.sh` per developer and `scripts/check-workspace.sh`.
10. Linear key: `gcloud secrets versions add harness-linear-api-key --data-file=-` from stdin.

**Network and image (unmerged PRs)**

11. Network: merge PR #32 (ENG-3, branch `ENG-3-network`), then `terraform plan`, `apply`, `scripts/check-network.sh`.
12. Image: merge PR #27 (ENG-4, branch `ENG-4-hardened-image`; code is in `images/harness-task/`). Then `images/harness-task/scripts/build-image.sh`, `check-image.sh`, `check-image-vm.sh`. Image build needs the NATed build subnet from step 11.

**Early POC VMs (optional)**

13. Recreate the VMs with gcloud by hand (they were never in Terraform). Copies of their scripts are in `archive/`. `vm-poc/startup.sh` is the boot script (reads tokens from VM metadata). `cma-worker-poc/install.sh` sets up the worker. Firewall rules for `cma-worker-vm` were `cma-allow-*` and `cma-deny-all-egress`; `vm-poc/firewall-kill.sh` is the kill-switch rule.

## Verify clean (after a full destroy)

Run after the destroy. Each should print nothing for harness items.

- [ ] `terraform -chdir=infra/harness state list` is empty.
- [ ] `gcloud storage buckets list --project spaces-poc-513618 --format="value(name)"` shows only `...-harness-tfstate` (plus any non-harness buckets).
- [ ] `gcloud storage ls gs://spaces-poc-513618-harness-tfstate/infra/` shows `orca-poc/` only.
- [ ] `gcloud firestore databases list --project spaces-poc-513618` has no `harness`.
- [ ] `gcloud secrets list --project spaces-poc-513618 --format="value(name)" | grep -E "^(harness|cma)-"` is empty.
- [ ] `gcloud iam service-accounts list --project spaces-poc-513618 --format="value(email)" | grep -E "^(harness|cma)-"` is empty.
- [ ] `gcloud compute instances list --project spaces-poc-513618 --format="value(name)" | grep -E "^(harness|cma)-"` is empty.
- [ ] `gcloud compute firewall-rules list --project spaces-poc-513618 --format="value(name)" | grep -E "^(cma|harness)-"` is empty.
- [ ] Orca still fine: `orca-poc-vm` RUNNING, 4 `orca-*` secrets present, `terraform -chdir=infra/orca-poc plan` shows no changes.
- [ ] devspaces untouched: `devspaces-*` and `gke-*` still listed.
- [ ] Credentials revoked (step 12).

## Recommendation

Nothing more is needed: billing for the harness is now about $0.12 a month. Revoke the three tokens that were in `harness-test-vm`'s metadata. Leave the Terraform, the state bucket (shared with Orca) and the Managed Agents objects as they are. Use the full-destroy appendix only if we decide the harness will never come back.
