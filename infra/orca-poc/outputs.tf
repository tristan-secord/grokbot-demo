output "project_id" {
  value = var.project_id
}

output "instance_name" {
  value = google_compute_instance.orca.name
}

output "zone" {
  value = google_compute_instance.orca.zone
}

output "internal_ip" {
  value = google_compute_instance.orca.network_interface[0].network_ip
}

output "service_account" {
  value = google_service_account.vm.email
}

output "secret_ids" {
  description = "Secret Manager containers. Values are added by hand; see README.md."
  value       = { for k, s in google_secret_manager_secret.this : k => s.secret_id }
}

output "orca_port" {
  value = var.orca_port
}

output "ssh_tunnel_command" {
  description = "Forward the loopback-bound Orca port to the same port on your laptop."
  value       = "gcloud compute ssh ${google_compute_instance.orca.name} --project ${var.project_id} --zone ${var.zone} --tunnel-through-iap -- -N -L ${var.orca_port}:127.0.0.1:${var.orca_port}"
}

output "bot_status_update_buckets" {
  description = "ENG-53: user name to bucket name."
  value       = { for k, b in google_storage_bucket.bot_status_updates : k => b.name }
}

output "chief_of_staff_reader_email" {
  description = "ENG-53: reader-only service account reserved for the Chief of staff bot."
  value       = google_service_account.chief_of_staff_reader.email
}
