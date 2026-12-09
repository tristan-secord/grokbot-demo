# infra/scout

Terraform root for the Scout VM: a small GCP VM that runs a Researcher bot and does public-web research through Anthropic's hosted web search and fetch tools only. Its own state (prefix `infra/scout`), applied independently of `infra/harness` and `infra/orca-poc`. infra/ stays Terraform-only.

This README covers ENG-32: the service account and the Anthropic API key secret. The VM, its startup script, the network and egress rules are ENG-31.

## Files

| File | Contents |
| --- | --- |
| `versions.tf` | Terraform >= 1.5, `google ~> 6.0`, the partial `gcs` backend, the provider with `default_labels = { purpose = "scout" }`. |
| `variables.tf` | `project_id` (`spaces-poc-513618`), `region` (`us-central1`). |
| `identity.tf` | The APIs it needs, the `scout-vm` service account, its log-writer role, the `scout-anthropic-api-key` secret and its per-secret accessor binding, outputs. |
| `test/identity.tftest.hcl` | Offline checks of those bindings with a mocked provider. |
| `backend.hcl.example`, `terraform.tfvars.example` | Templates for the git-ignored `backend.hcl` and `terraform.tfvars`. |

## What it creates

All in `spaces-poc-513618`. Every resource that supports labels has `purpose=scout`.

| Resource | Name | Notes |
| --- | --- | --- |
| Project APIs | IAM, Logging, Secret Manager | Never disabled on destroy (shared with other roots). |
| Service account | `scout-vm` | `roles/logging.logWriter` on the project; `roles/secretmanager.secretAccessor` on `scout-anthropic-api-key` only. No other role, no other secret, and no credentials for GitHub, Linear, Drive or Slack. |
| Secret Manager secret | `scout-anthropic-api-key` | Container only. No version and no value in code or state. |

## Checks that run without GCP credentials

```bash
terraform -chdir=infra/scout init -backend=false
terraform -chdir=infra/scout fmt -check -recursive
terraform -chdir=infra/scout validate
terraform -chdir=infra/scout test -test-directory=test   # Terraform 1.11+
```

## Plan and apply (owner, with credentials)

Needs the state bucket `spaces-poc-513618-harness-tfstate` from the `infra/harness` bootstrap.

```bash
cp infra/scout/backend.hcl.example infra/scout/backend.hcl   # git-ignored
terraform -chdir=infra/scout init -backend-config=backend.hcl
terraform -chdir=infra/scout plan -out=tfplan
terraform -chdir=infra/scout apply tfplan
```

## Setting the Anthropic API key (owner)

Terraform creates the empty secret only. The owner adds the key by hand, so it never reaches git, a tfvars file, shell history or Terraform state:

```bash
read -rs -p "Anthropic API key: " V && printf '%s' "$V" | gcloud secrets versions add scout-anthropic-api-key --project spaces-poc-513618 --data-file=-; unset V; echo
```

To rotate, add a new version the same way and disable the old one (`gcloud secrets versions disable <n> --secret scout-anthropic-api-key --project spaces-poc-513618`). Terraform does not track versions, so a later `plan` still shows no changes.
