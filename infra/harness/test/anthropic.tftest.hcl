# Offline, with a mocked provider (Terraform 1.11+ for override_during):
#   terraform -chdir=infra/harness init -backend=false
#   terraform -chdir=infra/harness test -test-directory=test
mock_provider "google" {}

override_resource {
  target          = google_service_account.proxy
  override_during = plan
  values = {
    member = "serviceAccount:harness-proxy@spaces-poc-513618.iam.gserviceaccount.com"
  }
}

run "one_secret_and_one_proxy_binding_per_developer" {
  command = plan

  variables {
    anthropic_key_people = ["alice", "bob"]
  }

  assert {
    condition     = toset([for s in google_secret_manager_secret.anthropic_key : s.secret_id]) == toset(["anthropic-key-alice", "anthropic-key-bob"])
    error_message = "Expected exactly anthropic-key-alice and anthropic-key-bob."
  }

  assert {
    condition     = length(google_secret_manager_secret_iam_member.proxy_anthropic_key_accessor) == 2
    error_message = "Expected one proxy binding per developer secret."
  }

  assert {
    condition = alltrue([
      for b in google_secret_manager_secret_iam_member.proxy_anthropic_key_accessor :
      b.role == "roles/secretmanager.secretAccessor" && b.member == "serviceAccount:harness-proxy@spaces-poc-513618.iam.gserviceaccount.com"
    ])
    error_message = "Only the proxy service account may hold secretAccessor on an Anthropic key secret."
  }

  assert {
    condition     = !contains(values(local.secrets), "harness-anthropic-api-key")
    error_message = "The shared harness-anthropic-api-key secret must be gone."
  }
}

run "no_developers_by_default" {
  command = plan

  assert {
    condition     = length(google_secret_manager_secret.anthropic_key) == 0
    error_message = "Default developer list should be empty."
  }
}

run "rejects_bad_slug" {
  command = plan

  variables {
    anthropic_key_people = ["Alice_Smith"]
  }

  expect_failures = [var.anthropic_key_people]
}
