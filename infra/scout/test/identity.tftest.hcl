# Offline, with a mocked provider (Terraform 1.11+ for override_during):
#   terraform -chdir=infra/scout init -backend=false
#   terraform -chdir=infra/scout test -test-directory=test
mock_provider "google" {}

override_resource {
  target          = google_service_account.scout
  override_during = plan
  values = {
    email  = "scout-vm@spaces-poc-513618.iam.gserviceaccount.com"
    member = "serviceAccount:scout-vm@spaces-poc-513618.iam.gserviceaccount.com"
  }
}

run "scout_has_log_writer_and_one_secret_only" {
  command = plan

  assert {
    condition     = google_project_iam_member.scout_log_writer.role == "roles/logging.logWriter" && google_project_iam_member.scout_log_writer.member == "serviceAccount:scout-vm@spaces-poc-513618.iam.gserviceaccount.com"
    error_message = "The only project role is roles/logging.logWriter for the Scout service account."
  }

  assert {
    condition     = google_secret_manager_secret.anthropic_api_key.secret_id == "scout-anthropic-api-key"
    error_message = "The secret id must be scout-anthropic-api-key."
  }

  assert {
    condition = (
      google_secret_manager_secret_iam_member.scout_anthropic_api_key_accessor.secret_id == "scout-anthropic-api-key" &&
      google_secret_manager_secret_iam_member.scout_anthropic_api_key_accessor.role == "roles/secretmanager.secretAccessor" &&
      google_secret_manager_secret_iam_member.scout_anthropic_api_key_accessor.member == "serviceAccount:scout-vm@spaces-poc-513618.iam.gserviceaccount.com"
    )
    error_message = "The Scout service account reads scout-anthropic-api-key only, through a per-secret binding."
  }
}
