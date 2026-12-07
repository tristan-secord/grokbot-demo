locals {
  # Containers only. Values are added by hand after apply and must never appear in
  # code or Terraform state, so there is no google_secret_manager_secret_version here.
  secrets = {
    github_app_private_key = "harness-github-app-private-key"
    anthropic_api_key      = "harness-anthropic-api-key"
    linear_api_key         = "harness-linear-api-key"
  }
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

# Only the proxy reads the secrets, granted per secret rather than project-wide.
resource "google_secret_manager_secret_iam_member" "proxy_accessor" {
  for_each = google_secret_manager_secret.this

  project   = var.project_id
  secret_id = each.value.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.proxy.member
}
