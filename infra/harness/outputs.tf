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

output "network" {
  value = google_compute_network.harness.name
}

output "task_subnet" {
  value = google_compute_subnetwork.tasks.name
}

output "proxy_subnet" {
  value = google_compute_subnetwork.proxy.name
}

output "proxy_nat_ip" {
  description = "Static IP the proxy's internet egress leaves from (Cloud NAT)."
  value       = google_compute_address.proxy_nat.address
}
