# Stop the VM overnight to save cost: off at 00:00, on at 06:00 US Eastern.
# Remove this file (and the resource_policies line in compute.tf) to run 24/7.
resource "google_compute_resource_policy" "overnight_off" {
  project = var.project_id
  name    = "orca-poc-overnight-off"
  region  = var.region

  instance_schedule_policy {
    vm_start_schedule { schedule = "0 6 * * *" }
    vm_stop_schedule { schedule = "0 0 * * *" }
    time_zone = "America/New_York"
  }

  depends_on = [google_project_service.this]
}

data "google_project" "this" {
  project_id = var.project_id
}

# The Compute Engine service agent starts and stops VMs on the schedule.
resource "google_project_iam_member" "schedule_agent" {
  project = var.project_id
  role    = "roles/compute.instanceAdmin.v1"
  member  = "serviceAccount:service-${data.google_project.this.number}@compute-system.iam.gserviceaccount.com"
}
