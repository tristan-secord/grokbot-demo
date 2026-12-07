# One Anthropic API key secret per developer (ENG-5), one per slug in
# var.anthropic_key_people. Each developer adds their own personal Console key as a
# version with scripts/add-anthropic-key.sh, so there is no
# google_secret_manager_secret_version here and no key value in state. See RUNBOOK.md.

resource "google_secret_manager_secret" "anthropic_key" {
  for_each = var.anthropic_key_people

  project   = var.project_id
  secret_id = "anthropic-key-${each.key}"

  replication {
    auto {}
  }

  depends_on = [google_project_service.this]
}

# Per secret, never project-wide. The task-VM service account gets nothing.
resource "google_secret_manager_secret_iam_member" "proxy_anthropic_key_accessor" {
  for_each = google_secret_manager_secret.anthropic_key

  project   = var.project_id
  secret_id = each.value.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.proxy.member
}
