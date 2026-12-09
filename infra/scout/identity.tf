# ENG-32: the Scout VM's identity and its one secret.
#
# The service account may write logs and read scout-anthropic-api-key. Nothing
# else: no other secret, no other project role, and no key for GitHub, Linear,
# Drive or Slack. The VM itself (ENG-31) attaches this account.

locals {
  # Only the APIs this file needs. Shared with other roots, so never disabled on destroy.
  identity_services = [
    "iam.googleapis.com",
    "logging.googleapis.com",
    "secretmanager.googleapis.com",
  ]
}

resource "google_project_service" "identity" {
  for_each = toset(local.identity_services)

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

resource "google_service_account" "scout" {
  project      = var.project_id
  account_id   = "scout-vm"
  display_name = "Scout VM"
  description  = "scout: log writer, secretAccessor on scout-anthropic-api-key only."

  depends_on = [google_project_service.identity]
}

# The only project-level role.
resource "google_project_iam_member" "scout_log_writer" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = google_service_account.scout.member
}

# Container only. The owner adds the value with `gcloud secrets versions add`
# (README.md), so it never appears in code or Terraform state and there is no
# google_secret_manager_secret_version here.
resource "google_secret_manager_secret" "anthropic_api_key" {
  project   = var.project_id
  secret_id = "scout-anthropic-api-key"

  replication {
    auto {}
  }

  depends_on = [google_project_service.identity]
}

# Read access on this one secret, never project-wide.
resource "google_secret_manager_secret_iam_member" "scout_anthropic_api_key_accessor" {
  project   = var.project_id
  secret_id = google_secret_manager_secret.anthropic_api_key.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.scout.member
}

output "scout_service_account" {
  description = "Email of the Scout VM service account."
  value       = google_service_account.scout.email
}

output "scout_anthropic_api_key_secret_id" {
  description = "Secret Manager secret the owner sets the Anthropic API key in; see README.md."
  value       = google_secret_manager_secret.anthropic_api_key.secret_id
}
