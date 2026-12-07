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
