locals {
  # compute.googleapis.com is enabled so scripts/check-quotas.sh can read Compute Engine quotas.
  services = [
    "cloudresourcemanager.googleapis.com",
    "compute.googleapis.com",
    "firestore.googleapis.com",
    "iam.googleapis.com",
    "secretmanager.googleapis.com",
    "storage.googleapis.com",
  ]

  # Containers only. Values are added by hand after apply and must never appear in
  # code or Terraform state, so there is no google_secret_manager_secret_version here.
  secrets = {
    github_app_private_key = "harness-github-app-private-key"
    anthropic_api_key      = "harness-anthropic-api-key"
    linear_api_key         = "harness-linear-api-key"
  }
}

resource "google_project_service" "this" {
  for_each = toset(local.services)

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# Buckets

resource "google_storage_bucket" "session_state" {
  name                        = "${var.project_id}-harness-session-state"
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
      days_since_noncurrent_time = 7
    }
    action {
      type = "Delete"
    }
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.this]
}

resource "google_storage_bucket" "logs" {
  name                        = "${var.project_id}-harness-logs"
  project                     = var.project_id
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.this]
}

# Firestore: session locks, ticket locks and ticket records.

resource "google_firestore_database" "harness" {
  project                           = var.project_id
  name                              = var.firestore_database_id
  location_id                       = var.region
  type                              = "FIRESTORE_NATIVE"
  delete_protection_state           = "DELETE_PROTECTION_ENABLED"
  point_in_time_recovery_enablement = "POINT_IN_TIME_RECOVERY_ENABLED"

  depends_on = [google_project_service.this]
}

# Secret Manager containers.

resource "google_secret_manager_secret" "this" {
  for_each = local.secrets

  project   = var.project_id
  secret_id = each.value

  replication {
    auto {}
  }

  depends_on = [google_project_service.this]
}

# Service accounts. Each gets only the access the approved plan names for T1;
# later tickets add the bindings their own components need.

resource "google_service_account" "proxy" {
  project      = var.project_id
  account_id   = "harness-proxy"
  display_name = "Harness egress and token proxy"

  depends_on = [google_project_service.this]
}

resource "google_service_account" "task_vm" {
  project      = var.project_id
  account_id   = "harness-task-vm"
  display_name = "Harness task VM"
  description  = "Must never hold secretAccessor on any secret."

  depends_on = [google_project_service.this]
}

# Only the proxy reads the secrets, granted per secret rather than project-wide.
resource "google_secret_manager_secret_iam_member" "proxy_accessor" {
  for_each = google_secret_manager_secret.this

  project   = var.project_id
  secret_id = each.value.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.proxy.member
}
