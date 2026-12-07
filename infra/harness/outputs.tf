output "project_id" {
  value = var.project_id
}

output "session_state_bucket" {
  value = google_storage_bucket.session_state.name
}

output "logs_bucket" {
  value = google_storage_bucket.logs.name
}

output "firestore_database" {
  value = google_firestore_database.harness.name
}

output "secret_ids" {
  description = "Secret Manager containers. Values are added by hand; see README.md."
  value       = { for k, s in google_secret_manager_secret.this : k => s.secret_id }
}

output "proxy_service_account" {
  value = google_service_account.proxy.email
}

output "task_vm_service_account" {
  value = google_service_account.task_vm.email
}

output "image_builder_service_account" {
  value = google_service_account.image_builder.email
}

output "image_ci_service_account" {
  description = "Value for the GitHub repository variable GCP_IMAGE_CI_SA."
  value       = google_service_account.image_ci.email
}

output "github_wif_provider" {
  description = "Value for the GitHub repository variable GCP_WIF_PROVIDER."
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "image_build_subnet" {
  value = google_compute_subnetwork.image_build.name
}
