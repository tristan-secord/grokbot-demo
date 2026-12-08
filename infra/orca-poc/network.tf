# Own VPC, subnet, Cloud Router and Cloud NAT. The VM has no external IP; NAT
# gives it outbound access, and the firewall policy in firewall.tf decides
# where that access may go.

resource "google_compute_network" "this" {
  project                 = var.project_id
  name                    = "orca-poc-vpc"
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"

  # Evaluate the orca-poc firewall policy before any VPC firewall rule, so the
  # policy's allowlist and deny-all decide egress.
  network_firewall_policy_enforcement_order = "BEFORE_CLASSIC_FIREWALL"

  depends_on = [google_project_service.this]
}

resource "google_compute_subnetwork" "this" {
  project                  = var.project_id
  name                     = "orca-poc-subnet"
  region                   = var.region
  network                  = google_compute_network.this.id
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true
}

resource "google_compute_router" "this" {
  project = var.project_id
  name    = "orca-poc-router"
  region  = var.region
  network = google_compute_network.this.id
}

resource "google_compute_router_nat" "this" {
  project                            = var.project_id
  name                               = "orca-poc-nat"
  router                             = google_compute_router.this.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"

  subnetwork {
    name                    = google_compute_subnetwork.this.id
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# Private Google Access through the private.googleapis.com VIP: *.googleapis.com
# resolves to 199.36.153.8/30 inside this VPC only, so Secret Manager, Logging,
# Monitoring and Cloud Storage are reachable with an IP-based allow rule that
# does not depend on FQDN matching or NAT.
locals {
  private_googleapis_ips = ["199.36.153.8", "199.36.153.9", "199.36.153.10", "199.36.153.11"]
}

resource "google_dns_managed_zone" "googleapis" {
  project     = var.project_id
  name        = "orca-poc-googleapis"
  dns_name    = "googleapis.com."
  description = "orca-poc: googleapis.com to the private.googleapis.com VIP."
  visibility  = "private"

  private_visibility_config {
    networks {
      network_url = google_compute_network.this.id
    }
  }

  depends_on = [google_project_service.this]
}

resource "google_dns_record_set" "private_googleapis_a" {
  project      = var.project_id
  managed_zone = google_dns_managed_zone.googleapis.name
  name         = "private.googleapis.com."
  type         = "A"
  ttl          = 300
  rrdatas      = local.private_googleapis_ips
}

resource "google_dns_record_set" "googleapis_cname" {
  project      = var.project_id
  managed_zone = google_dns_managed_zone.googleapis.name
  name         = "*.googleapis.com."
  type         = "CNAME"
  ttl          = 300
  rrdatas      = ["private.googleapis.com."]
}
