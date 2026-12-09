output "project_id" {
  value = var.project_id
}

output "instance_group" {
  description = "Regional managed instance group running the Scout VM."
  value       = google_compute_region_instance_group_manager.this.name
}

output "ilb_address" {
  description = "Internal load-balancer address clients dial: ws://<ilb_address>:<orca_port>."
  value       = google_compute_address.ilb.address
}

output "orca_port" {
  value = var.orca_port
}

# The service account and secret outputs (scout_service_account,
# scout_anthropic_api_key_secret_id) are in identity.tf.

output "client_source_ranges" {
  description = "Ranges allowed to reach the Orca port."
  value       = var.client_source_ranges
}

output "peered_client_vpcs" {
  value = keys(local.client_vpcs)
}

output "list_instances_command" {
  description = "Find the current Scout VM (its name and zone change when Spot preempts it)."
  value       = "gcloud compute instance-groups managed list-instances ${google_compute_region_instance_group_manager.this.name} --project ${var.project_id} --region ${var.region}"
}
