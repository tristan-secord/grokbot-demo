# The VM's own service account: write logs and metrics, read its own secrets
# (per-secret bindings in secrets.tf), nothing else.

resource "google_service_account" "vm" {
  project      = var.project_id
  account_id   = "orca-poc-vm"
  display_name = "Orca POC VM"
  description  = "orca-poc: secretAccessor on orca-* secrets only, log and metric writer."

  depends_on = [google_project_service.this]
}

resource "google_project_iam_member" "vm" {
  for_each = toset([
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
  ])

  project = var.project_id
  role    = each.value
  member  = google_service_account.vm.member
}
