# AI Agent Harness: infrastructure

Terraform for the harness described in `grokbot/plans/ai-agent-harness.md`. This folder currently holds the foundation (ticket T1, Linear ENG-2) and the per-developer Anthropic key secrets (T4, ENG-5; human steps in `RUNBOOK.md`). Later tickets add the network, image, task VMs and proxy.

## Files

One Terraform root module, split by area. Splitting or moving blocks between these files does not change any resource address.

| File | Contents |
| --- | --- |
| `versions.tf` | Terraform and provider versions, the partial `gcs` backend, the `google` provider. |
| `variables.tf` | Input variables (`project_id`, `region`, `firestore_database_id`, `anthropic_key_people`). |
| `outputs.tf` | Outputs: bucket names, Firestore database, secret IDs (including `anthropic_key_secret_ids`), service account emails. |
| `apis.tf` | Project services (`google_project_service.this`). |
| `storage.tf` | Session-state and logs buckets. |
| `firestore.tf` | The harness Firestore database. |
| `secrets.tf` | Secret Manager containers and the proxy's per-secret `secretAccessor` bindings. |
| `anthropic.tf` | One `anthropic-key-<person>` secret per developer, the proxy's per-secret `secretAccessor` on each, and each developer's `secretVersionAdder` on their own (T4). |
| `developers.auto.tfvars` | The committed developer list, `anthropic_key_people` (slug => `user:<Google account>`). Changes go through a PR. |
| `iam.tf` | Service accounts (`harness-proxy`, `harness-task-vm`). |
| `backend.hcl.example`, `terraform.tfvars.example` | Templates for the git-ignored `backend.hcl` and `terraform.tfvars`. (`developers.auto.tfvars` is the one tracked `*.auto.tfvars`.) |
| `scripts/` | Post-apply checks: `check-state.sh`, `check-iam.sh`, `check-quotas.sh`, `check-workspace.sh`; and `add-anthropic-key.sh`. |
| `test/` | Offline tests: `anthropic.tftest.hcl` (mocked provider), `check-anthropic-scripts.sh` (stubbed `gcloud` and `curl`), `check-iam-anthropic.sh` (`check-iam.sh` against fixture policies). |
| `RUNBOOK.md` | Human steps: Console organization, per-developer workspaces and spend limits, adding and checking keys, offboarding. |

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
shellcheck infra/harness/scripts/*.sh infra/harness/test/*.sh
```

## Plan and apply (human, with credentials)

```bash
terraform -chdir=infra/harness init -backend-config=backend.hcl
terraform -chdir=infra/harness plan -out=tfplan
```

On a clean project the plan shows only creates: the APIs, two buckets, the Firestore database, 2 + N `google_secret_manager_secret` resources (N = number of developers in `developers.auto.tfvars`), two service accounts and 2 + 2N `google_secret_manager_secret_iam_member` bindings (proxy accessor on every secret, plus each developer's versionAdder on their own). It must show no `google_secret_manager_secret_version`.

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

4. **Secret values (Tristan, by hand).** Add each value as a version of its container. Read from a file or stdin so the value never appears in shell history, code or Terraform:

   ```bash
   gcloud secrets versions add harness-github-app-private-key --project spaces-poc-513618 --data-file=/path/to/private-key.pem
   gcloud secrets versions add harness-linear-api-key         --project spaces-poc-513618 --data-file=-
   ```

   Anthropic keys are per developer: each developer adds their own with `scripts/add-anthropic-key.sh <person>`, and `scripts/check-workspace.sh <person>` tests it. See `RUNBOOK.md`.

   Terraform does not track versions, so a later `terraform plan` still shows no changes.

## Destroying

Both buckets have `lifecycle { prevent_destroy = true }`, so any plan that would destroy or replace them (including `terraform destroy`) fails with an error. Removing a bucket means deleting that block in a reviewed change first. They also have `force_destroy = false`, so even then the delete fails while the bucket holds objects (on the session-state bucket that includes noncurrent versions). The Firestore database keeps the provider's default `deletion_policy = "ABANDON"` and has delete protection on, so `destroy` only removes it from state and the database and its documents stay in the project. Disabling APIs on destroy is off.
