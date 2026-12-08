# Hardened task image (T3, Linear ENG-4): the builder VM's subnet and NAT, the
# firewall rules for the builder and for check-image.sh's test VM, the builder and
# CI service accounts, and Workload Identity Federation for the GitHub Actions
# workflow .github/workflows/harness-image.yml. The image source and its build and
# check scripts are in images/harness-task/ (see its README.md); the commands to
# run are in RUNBOOK.md.

locals {
  # The ENG-3 network (PR #32, not merged yet). Referenced by its ID instead of
  # a resource or data source so plan works on main before the network exists.
  # TODO(ENG-3): once network.tf is on main, use google_compute_network.harness.id
  # here, so Terraform orders the network before the build subnet.
  image_build_network_id = "projects/${var.project_id}/global/networks/${var.image_build_network}"

  image_builder_tag = "harness-image-builder"
  image_test_tag    = "harness-image-test"
  iap_ssh_cidr      = "35.235.240.0/20"
}

# Service accounts

resource "google_service_account" "image_builder" {
  project      = var.project_id
  account_id   = "harness-image-builder"
  display_name = "Harness image builder VM"
  description  = "Runs the image builder VM. No roles: the VM reports through guest attributes and the serial console."

  depends_on = [google_project_service.this]
}

resource "google_service_account" "image_ci" {
  project      = var.project_id
  account_id   = "harness-image-ci"
  display_name = "Harness image CI"
  description  = "Used by .github/workflows/harness-image.yml (via Workload Identity Federation) to build and publish the harness-task image."

  depends_on = [google_project_service.this]
}

# Only what images/harness-task/scripts/build-image.sh calls: create, poll, stop
# and delete the builder VM; create an image from its disk. No image delete, no
# firewall or network admin.
resource "google_project_iam_custom_role" "image_ci" {
  project     = var.project_id
  role_id     = "harnessImageCi"
  title       = "Harness image CI"
  description = "Build the harness-task image with images/harness-task/scripts/build-image.sh."
  permissions = [
    "compute.disks.create",
    "compute.disks.delete",
    "compute.disks.get",
    "compute.disks.use",
    "compute.disks.useReadOnly",
    "compute.globalOperations.get",
    "compute.images.create",
    "compute.images.get",
    "compute.images.getFromFamily",
    "compute.images.list",
    "compute.instances.create",
    "compute.instances.delete",
    "compute.instances.get",
    "compute.instances.getGuestAttributes",
    "compute.instances.getSerialPortOutput",
    "compute.instances.setMetadata",
    "compute.instances.setServiceAccount",
    "compute.instances.setTags",
    "compute.instances.stop",
    "compute.projects.get",
    "compute.zoneOperations.get",
    "compute.zones.get",
  ]
}

resource "google_project_iam_member" "image_ci" {
  project = var.project_id
  role    = google_project_iam_custom_role.image_ci.id
  member  = google_service_account.image_ci.member
}

# The CI identity may run VMs as the builder service account, and no other.
resource "google_service_account_iam_member" "image_ci_acts_as_builder" {
  service_account_id = google_service_account.image_builder.name
  role               = "roles/iam.serviceAccountUser"
  member             = google_service_account.image_ci.member
}

# The CI identity may place VMs in the build subnet only.
resource "google_compute_subnetwork_iam_member" "image_ci_network_user" {
  project    = var.project_id
  region     = var.region
  subnetwork = google_compute_subnetwork.image_build.name
  role       = "roles/compute.networkUser"
  member     = google_service_account.image_ci.member
}

# Workload Identity Federation for GitHub Actions. The provider accepts tokens
# from this repository only; impersonating the CI service account additionally
# requires a run on refs/heads/main.

resource "google_iam_workload_identity_pool" "github" {
  project                   = var.project_id
  workload_identity_pool_id = "harness-github"
  display_name              = "Harness GitHub Actions"
  description               = "GitHub Actions OIDC for ${var.github_repository}."

  depends_on = [google_project_service.this]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  project                            = var.project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github"
  display_name                       = "GitHub Actions"

  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }
  attribute_condition = "assertion.repository == \"${var.github_repository}\""

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account_iam_member" "image_ci_wif_main" {
  service_account_id = google_service_account.image_ci.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.ref/refs/heads/main"
}

# Build subnet with its own router and NAT, so the builder (no external IP) can
# reach apt, nodejs.org and npm while the ENG-3 proxy NAT stays proxy-only.

resource "google_compute_subnetwork" "image_build" {
  project                  = var.project_id
  name                     = "harness-image-build"
  region                   = var.region
  network                  = local.image_build_network_id
  ip_cidr_range            = var.image_build_subnet_cidr
  private_ip_google_access = true
}

resource "google_compute_router" "image_build" {
  project = var.project_id
  name    = "harness-image-build-router"
  region  = var.region
  network = local.image_build_network_id
}

resource "google_compute_router_nat" "image_build" {
  project = var.project_id
  name    = "harness-image-build-nat"
  router  = google_compute_router.image_build.name
  region  = var.region

  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"

  subnetwork {
    name                    = google_compute_subnetwork.image_build.id
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# The builder needs HTTP(S) out for apt, nodejs.org and the npm registry. ENG-3's
# deny-all-egress targets the task-VM service account, which the builder does not
# use; this explicit allow (own tag) keeps the builder working even if a broader
# deny is added later at a lower priority.
resource "google_compute_firewall" "image_builder_allow_egress" {
  project     = var.project_id
  name        = "harness-image-builder-allow-egress"
  network     = local.image_build_network_id
  description = "Image builder VM: HTTP(S) egress through the build-subnet NAT."
  direction   = "EGRESS"
  priority    = 1000

  target_tags        = [local.image_builder_tag]
  destination_ranges = ["0.0.0.0/0"]

  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }

  depends_on = [google_compute_subnetwork.image_build]
}

# images/harness-task/scripts/check-image.sh's throwaway test VM: SSH through IAP only.
resource "google_compute_firewall" "image_test_allow_iap_ssh" {
  project     = var.project_id
  name        = "harness-image-test-allow-iap-ssh"
  network     = local.image_build_network_id
  description = "check-image.sh test VM: SSH from IAP TCP forwarding only."
  direction   = "INGRESS"
  priority    = 1000

  target_tags   = [local.image_test_tag]
  source_ranges = [local.iap_ssh_cidr]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  depends_on = [google_compute_subnetwork.image_build]
}
