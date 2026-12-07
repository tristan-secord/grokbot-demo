# Offline, with a mocked provider (Terraform 1.11+ for override_during):
#   terraform -chdir=infra/harness init -backend=false
#   terraform -chdir=infra/harness test -test-directory=test
# Each run sets anthropic_key_people itself, so developers.auto.tfvars is not used.
mock_provider "google" {}

override_resource {
  target          = google_service_account.proxy
  override_during = plan
  values = {
    member = "serviceAccount:harness-proxy@spaces-poc-513618.iam.gserviceaccount.com"
  }
}

run "per_developer_secret_proxy_reader_and_own_version_adder" {
  command = plan

  variables {
    anthropic_key_people = {
      alice = "user:alice@example.com"
      bob   = "user:bob@example.com"
    }
  }

  assert {
    condition     = toset([for s in google_secret_manager_secret.anthropic_key : s.secret_id]) == toset(["anthropic-key-alice", "anthropic-key-bob"])
    error_message = "Expected exactly anthropic-key-alice and anthropic-key-bob."
  }

  assert {
    condition = alltrue([
      for p, b in google_secret_manager_secret_iam_member.proxy_anthropic_key_accessor :
      b.secret_id == "anthropic-key-${p}" && b.role == "roles/secretmanager.secretAccessor" && b.member == "serviceAccount:harness-proxy@spaces-poc-513618.iam.gserviceaccount.com"
    ]) && length(google_secret_manager_secret_iam_member.proxy_anthropic_key_accessor) == 2
    error_message = "Each developer secret needs exactly one proxy secretAccessor binding."
  }

  assert {
    condition = {
      for p, b in google_secret_manager_secret_iam_member.developer_anthropic_key_version_adder :
      b.secret_id => "${b.role} ${b.member}"
      } == {
      "anthropic-key-alice" = "roles/secretmanager.secretVersionAdder user:alice@example.com"
      "anthropic-key-bob"   = "roles/secretmanager.secretVersionAdder user:bob@example.com"
    }
    error_message = "Each developer gets secretVersionAdder on their own secret only."
  }

  assert {
    condition     = !contains(values(local.secrets), "harness-anthropic-api-key")
    error_message = "The shared harness-anthropic-api-key secret must be gone."
  }
}

run "no_developers" {
  command = plan

  variables {
    anthropic_key_people = {}
  }

  assert {
    condition     = length(google_secret_manager_secret.anthropic_key) == 0 && length(google_secret_manager_secret_iam_member.developer_anthropic_key_version_adder) == 0
    error_message = "An empty developer list plans no Anthropic secrets or bindings."
  }
}

run "rejects_bad_slug" {
  command = plan

  variables {
    anthropic_key_people = { "Alice_Smith" = "user:alice@example.com" }
  }

  expect_failures = [var.anthropic_key_people]
}

run "rejects_placeholder_or_non_user_member" {
  command = plan

  variables {
    anthropic_key_people = { tristan = "user:REPLACE-WITH-TRISTANS-GOOGLE-ACCOUNT" }
  }

  expect_failures = [var.anthropic_key_people]
}
