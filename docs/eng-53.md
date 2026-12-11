# ENG-53: GCS bucket per user for bot status and docs

Ticket: https://linear.app/tristan-secord/issue/ENG-53/gcs-bucket-per-user-for-bot-status-and-docs

> One bucket per human user that they can write to; a later Chief of staff bot gets read access to all.

Status: proposal. This is a design document only. It changes no code, no bot file and no infrastructure.

Why docs only: the acceptance criteria ask for Terraform, but all Terraform in this repo lives in `infra/harness`, and the developer worker for this ticket may not edit `infra/`. The ticket also names the `alerts` service, which is a stub that takes no code without an approved plan. The question was sent to the Alerts EM coordinator, which stopped without answering, so the worker chose the option that breaks no rule: write the Terraform and the path layout here, ready to copy into `infra/harness` in a follow-up pull request by someone allowed to edit it. Choices not already fixed by the ticket or the repo are marked **Proposed**.

## 1. What exists today

- `infra/harness/storage.tf` defines two buckets (`session_state`, `logs`) named `${var.project_id}-harness-<name>`, in `var.region`, with uniform bucket-level access, enforced public access prevention, `force_destroy = false` and `prevent_destroy = true`.
- `infra/harness/variables.tf` sets `project_id` (default `spaces-poc-513618`) and `region` (default `us-central1`).
- `infra/harness/developers.auto.tfvars` holds `anthropic_key_people`, a map of developer slug to `"user:<Google account>"`. Adding or removing a developer is a pull request against that file.
- `grokbot/bots/chief-of-staff.md` defines the Chief of staff bot. There is no GCP service account for it yet.

## 2. Proposed Terraform

Proposed file: `infra/harness/user-buckets.tf`. It reuses the existing developer list so there is one place to add or offboard a person.

```hcl
# One bucket per human developer for bot status and docs (ENG-53).
# Developers come from var.anthropic_key_people (developers.auto.tfvars).

resource "google_storage_bucket" "user_docs" {
  for_each = var.anthropic_key_people

  name                        = "${var.project_id}-user-docs-${each.key}"
  project                     = var.project_id
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  versioning {
    enabled = true
  }

  lifecycle_rule {
    condition {
      days_since_noncurrent_time = 30
    }
    action {
      type = "Delete"
    }
  }

  labels = {
    purpose = "user-docs"
    owner   = each.key
  }

  depends_on = [google_project_service.this]
}

# The owner writes (create, overwrite, delete, list) objects in their own bucket only.
resource "google_storage_bucket_iam_member" "user_docs_owner_write" {
  for_each = var.anthropic_key_people

  bucket = google_storage_bucket.user_docs[each.key].name
  role   = "roles/storage.objectAdmin"
  member = each.value
}

# Reserved identity for the later Chief of staff bot. It has no key; whatever
# runs the bot impersonates it or attaches it to its VM.
resource "google_service_account" "chief_of_staff_reader" {
  project      = var.project_id
  account_id   = "chief-of-staff-reader"
  display_name = "Chief of staff bot (read-only user docs)"
}

# Read-only on every user bucket.
resource "google_storage_bucket_iam_member" "user_docs_chief_of_staff_read" {
  for_each = var.anthropic_key_people

  bucket = google_storage_bucket.user_docs[each.key].name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.chief_of_staff_reader.email}"
}
```

Proposed addition to `infra/harness/outputs.tf`:

```hcl
output "user_docs_buckets" {
  value = { for k, b in google_storage_bucket.user_docs : k => b.name }
}

output "chief_of_staff_reader_email" {
  value = google_service_account.chief_of_staff_reader.email
}
```

Notes on the choices:

- **Proposed:** bucket name `<project_id>-user-docs-<slug>`, matching the existing `<project_id>-harness-<name>` pattern. Bucket names are global, so the project id prefix avoids collisions. Slugs must be lowercase letters, digits and dashes.
- **Proposed:** `roles/storage.objectAdmin` for the owner, so they can overwrite and delete their own status files. `roles/storage.objectCreator` alone cannot overwrite.
- **Proposed:** a new service account `chief-of-staff-reader` with `roles/storage.objectViewer` on every user bucket. It is created now but nothing uses it until the Chief of staff bot is wired up ("reserved"). No key is created.
- **Proposed:** versioning on, noncurrent versions deleted after 30 days, so an accidental overwrite can be undone.
- **Proposed:** no `prevent_destroy`, unlike the harness buckets, so offboarding a developer by removing their line from `developers.auto.tfvars` can delete their bucket. `force_destroy = false` still makes Terraform fail if the bucket holds objects, so someone must empty it on purpose first.
- No developer gets access to another developer's bucket. Project-level roles (for example Owner) still see everything; that is unchanged.

## 3. Path layout

Every object is Markdown (`text/markdown`) unless noted. Dates are `YYYY-MM-DD` in UTC. Names are lowercase with dashes.

```
gs://<project_id>-user-docs-<slug>/
  status/<YYYY-MM-DD>.md        one status note per day; rewriting the same day replaces it
  docs/<topic>.md               longer living docs (design notes, how-tos); <topic> is a dash-case name
  docs/<topic>/<page>.md        optional sub-pages for a large topic
  README.md                     optional: who this bucket belongs to and anything the reader should know first
```

Rules for writers:

- `status/<date>.md` starts with a level-1 heading `# Status <YYYY-MM-DD>` and is short: what moved, what is blocked, what is next. The Chief of staff bot reads the latest few dates; it does not need history beyond what versioning keeps.
- Do not put secrets, keys, customer data or ticket lists that belong in Linear in these buckets.
- Only the bucket's owner and the Chief of staff reader can see it; anything meant for the team goes in the repo or Linear instead.

Example: `gs://spaces-poc-513618-user-docs-tristan/status/2026-12-11.md`.

## 4. Rollout

1. A pull request by someone allowed to edit `infra/` copies section 2 into `infra/harness/user-buckets.tf` and `outputs.tf`.
2. `terraform plan` in `infra/harness`. It still fails until the placeholder account in `developers.auto.tfvars` is replaced (see `RUNBOOK.md`).
3. A human runs `terraform apply`.
4. Later, the Chief of staff bot ticket grants its runtime permission to impersonate `chief-of-staff-reader` (`roles/iam.serviceAccountTokenCreator` on that account). That is out of scope here.

## Open questions

1. Is copying this into `infra/harness` the right home, and who opens that pull request? (Asked of the Alerts EM coordinator; no answer before it stopped.)
2. Should the Chief of staff reader be a new service account as proposed, or an existing identity?
3. Bucket naming, region (`us-central1` proposed) and the 30-day noncurrent-version retention are proposals and need a human yes.
