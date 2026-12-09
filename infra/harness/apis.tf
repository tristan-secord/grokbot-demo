locals {
  # compute.googleapis.com is enabled so scripts/check-quotas.sh can read Compute Engine quotas.
  # dns, iap and logging are for the network (T2): the private googleapis.com zone,
  # IAP SSH, and reading VPC flow logs and firewall logs.
  # iamcredentials and sts are for Workload Identity Federation (image CI, T3);
  # iap is also for check-image.sh's IAP SSH.
  services = [
    "cloudresourcemanager.googleapis.com",
    "compute.googleapis.com",
    "dns.googleapis.com",
    "firestore.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "iap.googleapis.com",
    "logging.googleapis.com",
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
