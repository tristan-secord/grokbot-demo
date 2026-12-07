locals {
  # compute.googleapis.com is enabled so scripts/check-quotas.sh can read Compute Engine quotas.
  # iamcredentials and sts are for Workload Identity Federation (image CI, T3);
  # iap is for check-image.sh's IAP SSH.
  services = [
    "cloudresourcemanager.googleapis.com",
    "compute.googleapis.com",
    "firestore.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "iap.googleapis.com",
    "secretmanager.googleapis.com",
    "storage.googleapis.com",
    "sts.googleapis.com",
  ]
}

resource "google_project_service" "this" {
  for_each = toset(local.services)

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}
