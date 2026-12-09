locals {
  # iam, logging and secretmanager are enabled in identity.tf (ENG-32).
  services = [
    "compute.googleapis.com",
    "dns.googleapis.com",
    "iap.googleapis.com",
    "monitoring.googleapis.com",
    # Cloud NGFW Standard: FQDN objects in the firewall policy rules need this API.
    "networksecurity.googleapis.com",
  ]
}

# Shared with other modules in the project, so never disabled on destroy.
resource "google_project_service" "this" {
  for_each = toset(local.services)

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}
