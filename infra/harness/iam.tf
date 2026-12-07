# Service accounts. Each gets only the access the approved plan names for T1;
# later tickets add the bindings their own components need.

resource "google_service_account" "proxy" {
  project      = var.project_id
  account_id   = "harness-proxy"
  display_name = "Harness egress and token proxy"

  depends_on = [google_project_service.this]
}

resource "google_service_account" "task_vm" {
  project      = var.project_id
  account_id   = "harness-task-vm"
  display_name = "Harness task VM"
  description  = "Must never hold secretAccessor on any secret."

  depends_on = [google_project_service.this]
}
