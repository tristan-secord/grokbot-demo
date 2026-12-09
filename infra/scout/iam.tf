# The Scout VM's own service account: write logs and metrics (same project roles
# as orca-poc-vm), read scout-anthropic-api-key only (secrets.tf), nothing else.
# No GitHub, Linear, Drive or Slack credentials exist for Scout.

resource "google_service_account" "vm" {
  project      = var.project_id
  account_id   = "scout-vm"
  display_name = "Scout VM"
  description  = "scout: secretAccessor on scout-anthropic-api-key only, log and metric writer."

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
