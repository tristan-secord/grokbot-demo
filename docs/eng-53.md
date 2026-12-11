# ENG-53: GCS bucket per user for bot status and docs

Ticket: https://linear.app/tristan-secord/issue/ENG-53/gcs-bucket-per-user-for-bot-status-and-docs

> One bucket per human user that they can write to; a later Chief of staff bot gets read access to all.

## Where it lives

The Terraform is `infra/orca-poc/storage.tf`, with the users read from the `developers` variable (`infra/orca-poc/variables.tf`), set in the committed `infra/orca-poc/developers.auto.tfvars`, and two outputs in `infra/orca-poc/outputs.tf`. It sits in `infra/orca-poc`, not `infra/harness`, because each user later gets a VM and an Orca Terraform apply there (owner decision, via the EM). It is not applied yet.

## What it creates

- **One bucket per human user**, named `<users_name>-bot-status-updates`, one per entry in `developers` (a map of user name to `{ google_account = "user:<Google account>", github_login = optional }`). The bucket is named after the user, not the EM or the project (owner decision). User names are lowercase letters, digits and hyphens, at most 44 characters, so the bucket name stays within 63. Uniform bucket-level access, public access prevention enforced, versioning on, noncurrent versions deleted after 30 days, label `user=<users_name>`.
- **User write:** the entry's `google_account` gets `roles/storage.objectAdmin` on their own bucket only, so they can create, overwrite, delete and list. No user can read another user's bucket.
- **Chief of staff reader:** a new service account `chief-of-staff-reader` with `roles/storage.objectViewer` on every user bucket and nothing else (owner decision). It is reserved: no key is created and nothing uses it until the Chief of staff bot is wired up.

Adding or removing a user is a pull request that edits `infra/orca-poc/developers.auto.tfvars` (owner decision). The same list is meant to be reused later for emails, GCP access, VPN and other per-user setup. It is seeded with `tristan` and a placeholder Google account, so `terraform plan` fails validation until the placeholder is replaced. `force_destroy = false`: removing a user whose bucket still holds objects fails until someone empties it on purpose.

## Path layout

Every object is Markdown (`text/markdown`) unless noted. Dates are `YYYY-MM-DD` in UTC. Names are lowercase with dashes.

```
gs://<users_name>-bot-status-updates/
  status/<YYYY-MM-DD>.md        one status note per day; rewriting the same day replaces it (the old copy stays as a noncurrent version for 30 days)
  docs/<topic>.md               longer living docs (design notes, how-tos); <topic> is a dash-case name
  docs/<topic>/<page>.md        optional sub-pages for a large topic
  README.md                     optional: who this bucket belongs to and what the reader should know first
```

Rules for writers:

- `status/<YYYY-MM-DD>.md` starts with `# Status <YYYY-MM-DD>` and stays short: what moved, what is blocked, what is next.
- No secrets, keys or customer data. Anything meant for the whole team goes in the repo or Linear instead.

Example: `gs://example-user-bot-status-updates/status/2026-12-11.md`.

## Not in this ticket

- Applying the Terraform (a human runs `terraform apply` in `infra/orca-poc`).
- Letting the Chief of staff bot's runtime impersonate `chief-of-staff-reader` (`roles/iam.serviceAccountTokenCreator` on that account). That belongs to the Chief of staff bot ticket.
