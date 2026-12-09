# harness-test: retired, cleaned up, and how to rebuild

**Status: retired Dec 9, 2026. Everything except the code is deleted.** The code, the Terraform and the archived scripts stay in the repo. The tag `harness-test-final` (`f759fff`) marks the last state of `main` that matched the cloud.

Why: the two options now are **Grok Bot + Claude Managed Agents** (no VM for us to run) and **Orca in our own infrastructure**. A VM harness for Claude Code sessions is neither.

## What was deleted (Dec 9, 2026)

| What | Name | How to recreate |
| --- | --- | --- |
| Terraform foundation, 17 resources | 2 buckets, Firestore `harness`, 3 secrets + 3 IAM bindings, 2 service accounts (`harness-proxy`, `harness-task-vm`), 6 APIs | "Recreate", steps 3 to 7 |
| Firestore database | `harness` (Terraform only forgets it; deleted with gcloud) | Same, Terraform creates it |
| VMs + boot disks | `harness-test-vm`, `cma-worker-vm` (e2-standard-2, us-central1-a, default network) | "Recreate", step 16, scripts in `archive/` |
| Firewall rules | `cma-allow-anthropic`, `-github`, `-googleapis-private`, `-npm`, `cma-deny-all-egress` (network `default`, target tag `cma-worker`) | Step 17 |
| Service account | `cma-worker@` (secretAccessor on the two `cma` secrets only) | Step 17 |
| Secrets | `cma-harness-env-key`, `harness-gh-token` | Step 17 |
| Terraform state | `infra/harness/` objects in the state bucket | Recreated by `terraform init` |
| Managed Agents | 5 environments, 4 agents, 1 vault (+2 credentials), 14 sessions (archived; vault deleted) | "Managed Agents config" below |

Terraform did **not** disable the project APIs (`disable_on_destroy = false`).

## What is still there, and why

| Item | Why it stays |
| --- | --- |
| `infra/harness/`, `docs/harness-test/archive/`, branches ENG-3, ENG-4, ENG-5 (PRs #27, #29, #32) | The code. Decision Dec 9, 2026. |
| Project `spaces-poc-513618`, `default` network, default Compute service account | Shared with Orca and devspaces. |
| State bucket `spaces-poc-513618-harness-tfstate` | Holds Orca's state (`infra/orca-poc/`). Never delete it from here. |
| PRs #7 to #22 and their branches, branch `harness-test` | All still **open**, so not deleted. Close the PRs, then delete the branches (`git push origin --delete <branch>`). |
| `ANTHROPIC_HARNESS_BUILD_KEY` (bot secret) | Not touched. It is the key the Managed Agents tests used; whether anything new depends on it is Tristan's call. |
| ENG-7 GitHub App | No API can remove it from here. See the manual checklist. |
| Linear ENG-2 to ENG-23 | Left alone. Tristan closes them. |

Cost left: about $0 a month (the bucket is shared with Orca).

## Manual checklist (Tristan): keys, tokens and apps

No API revoke is available from the box. Do each by hand, then tick it.

- [ ] **GitHub App from ENG-7.** Uninstall: https://github.com/settings/installations. Delete: https://github.com/settings/apps (open the app, **Advanced**, **Delete GitHub App**). Its private key was in Secret Manager; that secret is gone, but the key stays valid until the App is deleted.
- [ ] **GitHub personal access token(s)** used as `gh-token` on `harness-test-vm`, as `harness-gh-token`, and in the vault credential "GitHub token (tristan-secord) for harness-test". Classic: https://github.com/settings/tokens. Fine-grained: https://github.com/settings/personal-access-tokens.
- [ ] **Anthropic API keys** that were on the VM (`anthropic-api-key` metadata) and any "agent-test" POC key: https://platform.claude.com/settings/keys. The box cannot tell which key is which; match by name and last-used date.
- [ ] **Claude Pro OAuth token** (`claude-oauth-token`, from `claude setup-token`) used for the subscription test: https://claude.ai/settings. Look under the Claude Code or connected apps section and revoke the session. If it is not listed, changing your Claude password signs out all sessions.
- [ ] **Anthropic environment key** for the self-hosted worker POC (generated in the Console): https://platform.claude.com/settings/keys, if one exists.
- [ ] (Optional) webhook.site tokens from the kill-switch drill expire on their own. Nothing to do.

No Linear key value was ever stored (`harness-linear-api-key` had no version).

## Hard rules for any further cleanup

- Project `spaces-poc-513618` is **shared** with devspaces and Orca. Delete by exact name only.
- Never delete the state bucket, the `default` network, the default Compute service account, or any NAT IP.
- Agents never merge or push to `main`.

## What it was

| Piece | What | Ticket |
| --- | --- | --- |
| Foundation | Terraform in `infra/harness/`: APIs, 2 buckets, Firestore, 3 secrets, 2 service accounts | ENG-2, ENG-22 |
| GitHub guardrails | GitHub App runbook, protection on `main`, `check-github.sh` | ENG-7 |
| Network, image, Anthropic keys | Written and reviewed, **never merged, never applied** | ENG-3 (#32), ENG-4 (#27), ENG-5 (#29) |
| Early POC VMs | `harness-test-vm` and `cma-worker-vm`, made by hand with gcloud | Dec 7 tests |
| Managed Agents tests | Environments, agents, vault, sessions in Anthropic | Dec 7 tests |

## Managed Agents config

Full config (models, system prompts, tools, networking, vault credential shape) is in [`managed-agents-config.json`](managed-agents-config.json). It has no secret values. To recreate: `POST /v1/environments`, `POST /v1/agents`, `POST /v1/vaults` and `POST /v1/vaults/{id}/credentials` with those bodies (see the Managed Agents docs). Agents cannot be un-archived, so recreate them as new ones.

| Object | Name | Model / type | Network or notes |
| --- | --- | --- | --- |
| Agent | `harness-test-coder` | claude-sonnet-5-5, high effort | Test runs: one ticket, PR to the test branch |
| Agent | `ai-harness-eng4`, `ai-harness-eng7` | claude-opus-5-5, medium | Infra engineer, never push |
| Agent | `ai-harness-gh-api-push` | claude-sonnet-5-5, low | Runs given shell commands only |
| Environment | `harness-test-limited` | cloud, limited | github.com, api.github.com, codeload.github.com, registry.npmjs.org |
| Environment | `harness-drill-open-webhook` | cloud, limited | Same plus webhook.site (kill-switch drill) |
| Environment | `eng4-hardened-image` | cloud, limited | github, codeload, objects.githubusercontent, HashiCorp hosts |
| Environment | `eng7-zero-approvals` | cloud, limited | No hosts |
| Environment | `harness-selfhosted-poc` | self_hosted | For the `cma-worker-vm` worker |
| Vault | `harness-test GitHub` | `environment_variable` credential `GH_TOKEN`, hosts github.com and api.github.com | Value is write-only: create a new token |

## Recreate: ordered steps

Only if we revive it. The code is on `main` (`infra/harness/`) and the ENG-3, ENG-4, ENG-5 branches; the tag `harness-test-final` marks the last matching state.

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
9. Anthropic keys (ENG-5, on `main`): replace the placeholder in `infra/harness/developers.auto.tfvars` with real Google accounts (plan fails until then), apply, then run `scripts/add-anthropic-key.sh` per developer and `scripts/check-workspace.sh`.
10. Linear key: `gcloud secrets versions add harness-linear-api-key --data-file=-` from stdin.

**Network and image (unmerged PRs)**

11. Network: on `main` (ENG-3, PR #32): `terraform plan`, `apply`, `scripts/check-network.sh`.
12. Image: on `main` (ENG-4, PR #27; code is in `images/harness-task/`): apply, then `images/harness-task/scripts/build-image.sh`, `check-image.sh`, `check-image-vm.sh`. Image build needs the NATed build subnet from step 11.

**Early POC VMs (optional)**

13. Recreate the VMs with gcloud by hand (they were never in Terraform). Copies of their scripts are in `archive/`. `vm-poc/startup.sh` is the boot script (reads tokens from VM metadata). `cma-worker-poc/install.sh` sets up the worker. Firewall rules for `cma-worker-vm` were `cma-allow-*` and `cma-deny-all-egress`; `vm-poc/firewall-kill.sh` is the kill-switch rule.

**Out-of-band items (step numbers used in the table above)**

16. VMs: `gcloud compute instances create harness-test-vm --zone us-central1-a --machine-type e2-standard-2 --labels harness=test --tags harness-test --metadata-from-file startup-script=docs/harness-test/archive/vm-poc/startup.sh` and add `anthropic-api-key`, `gh-token`, `claude-oauth-token` metadata from files. For the worker: same with `--labels purpose=harness-test --tags cma-worker --service-account cma-worker@...`, then run `archive/cma-worker-poc/install.sh`.
17. Worker support: create the `cma-worker@` service account, the secrets `cma-harness-env-key` and `harness-gh-token` (value from stdin), grant the service account `secretAccessor` on those two only, and the five `cma-*` firewall rules (allow 443 to Anthropic and GitHub ranges, npm, `private.googleapis.com` 199.36.153.8/30; deny all other egress for tag `cma-worker`). Details of the ranges are in `archive/cma-worker-poc/` and the Dec 7 test notes.

## Verify clean

Run Dec 9, 2026 after the cleanup. Each harness check printed nothing.

- [x] `terraform state list` for `infra/harness` is empty (state objects deleted).
- [x] `gcloud storage buckets list` shows only `spaces-poc-513618-harness-tfstate`.
- [x] `gcloud storage ls gs://spaces-poc-513618-harness-tfstate/infra/` shows only `orca-poc/`.
- [x] `gcloud firestore databases list` is empty.
- [x] Secrets, service accounts, VMs and firewall rules matching `^(harness|cma)-` are all empty.
- [x] Orca intact: `orca-poc-vm` RUNNING, 4 `orca-*` secrets, `orca-poc-vpc`.
- [x] Managed Agents: no active agents, environments, vaults or sessions.
- [ ] Manual checklist above done.

## Recommendation

Do the manual checklist first: the tokens that were on the VM are still valid. Then close PRs #7 to #22 and delete their branches. Rebuild only if the Grok Bot path fails; start from the `harness-test-final` tag.
