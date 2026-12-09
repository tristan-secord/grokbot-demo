# Own VPC, subnet, Cloud Router and Cloud NAT, as in infra/orca-poc. The VM has
# no external IP; NAT gives it outbound access, and the firewall policy in
# firewall.tf decides where that access may go. Clients reach Scout over VPC
# peering (peering.tf) through the internal load balancer (compute.tf).

resource "google_compute_network" "this" {
  project                 = var.project_id
  name                    = "scout-vpc"
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"

  # Evaluate the scout firewall policy before any VPC firewall rule, so the
  # policy's allowlist and deny-all decide traffic.
  network_firewall_policy_enforcement_order = "BEFORE_CLASSIC_FIREWALL"

  depends_on = [google_project_service.this]
}

resource "google_compute_subnetwork" "this" {
  project                  = var.project_id
  name                     = "scout-subnet"
  region                   = var.region
  network                  = google_compute_network.this.id
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true
}

resource "google_compute_router" "this" {
  project = var.project_id
  name    = "scout-router"
  region  = var.region
  network = google_compute_network.this.id
}

resource "google_compute_router_nat" "this" {
  project                            = var.project_id
  name                               = "scout-nat"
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
# resolves to 199.36.153.8/30 inside this VPC only, so Secret Manager, Logging
# and Monitoring are reachable with an IP-based allow rule.
locals {
  private_googleapis_cidr = "199.36.153.8/30"
  private_googleapis_ips  = ["199.36.153.8", "199.36.153.9", "199.36.153.10", "199.36.153.11"]
}

resource "google_dns_managed_zone" "googleapis" {
  project     = var.project_id
  name        = "scout-googleapis"
  dns_name    = "googleapis.com."
  description = "scout: googleapis.com to the private.googleapis.com VIP."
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
