locals {
  # Containers only. Values are added by hand with `gcloud secrets versions add`
  # and must never appear in code or Terraform state, so there is no
  # google_secret_manager_secret_version here.
  #
  # env: environment variables of the orca service that receive the value.
  secrets = {
    anthropic_api_key = { id = "orca-anthropic-api-key", env = ["ANTHROPIC_API_KEY"] }
    github_token      = { id = "orca-github-token", env = ["GH_TOKEN", "GITHUB_TOKEN"] }
    slack_token       = { id = "orca-slack-token", env = ["SLACK_TOKEN"] }
    linear_token      = { id = "orca-linear-token", env = ["LINEAR_API_KEY"] }
  }
}

resource "google_secret_manager_secret" "this" {
  for_each = local.secrets

  project   = var.project_id
  secret_id = each.value.id

  replication {
    auto {}
  }

  depends_on = [google_project_service.this]
}

# Only the orca-poc VM reads these, granted per secret rather than project-wide.
resource "google_secret_manager_secret_iam_member" "vm_accessor" {
  for_each = google_secret_manager_secret.this

  project   = var.project_id
  secret_id = each.value.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.vm.member
}
