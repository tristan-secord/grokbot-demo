# Network (T2). Task VMs get no external IP and may only reach the proxy and
# Google APIs (Private Google Access through private.googleapis.com). Only the
# proxy subnet is NATed, through one static IP.
#
# Firewall rules target service accounts, not network tags: a tag can be added to
# any VM by anyone who can edit it, while running as a service account needs
# iam.serviceAccountUser on it.

locals {
  # private.googleapis.com. Reached through the default internet gateway, but
  # traffic stays on Google's network.
  private_google_apis_cidr = "199.36.153.8/30"
  private_google_apis_ips  = ["199.36.153.8", "199.36.153.9", "199.36.153.10", "199.36.153.11"]

  # Google's IAP TCP forwarding range.
  iap_source_cidr = "35.235.240.0/20"

  subnet_flow_logs = {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 1.0
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_network" "harness" {
  project                 = var.project_id
  name                    = "harness"
  description             = "AI Agent Harness. Task VMs egress only to the proxy and Google APIs."
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"

  depends_on = [google_project_service.this]
}

resource "google_compute_subnetwork" "tasks" {
  project                  = var.project_id
  name                     = "harness-tasks"
  region                   = var.region
  network                  = google_compute_network.harness.id
  ip_cidr_range            = var.task_subnet_cidr
  private_ip_google_access = true

  log_config {
    aggregation_interval = local.subnet_flow_logs.aggregation_interval
    flow_sampling        = local.subnet_flow_logs.flow_sampling
    metadata             = local.subnet_flow_logs.metadata
  }
}

resource "google_compute_subnetwork" "proxy" {
  project                  = var.project_id
  name                     = "harness-proxy"
  region                   = var.region
  network                  = google_compute_network.harness.id
  ip_cidr_range            = var.proxy_subnet_cidr
  private_ip_google_access = true

  log_config {
    aggregation_interval = local.subnet_flow_logs.aggregation_interval
    flow_sampling        = local.subnet_flow_logs.flow_sampling
    metadata             = local.subnet_flow_logs.metadata
  }
}

# Explicit route so Private Google Access does not depend on the default route.
resource "google_compute_route" "private_google_apis" {
  project          = var.project_id
  name             = "harness-private-google-apis"
  network          = google_compute_network.harness.id
  dest_range       = local.private_google_apis_cidr
  next_hop_gateway = "default-internet-gateway"
  priority         = 900
}

# Resolve *.googleapis.com to private.googleapis.com inside the VPC, so Google API
# traffic lands on the one range the task-VM egress allows.
resource "google_dns_managed_zone" "googleapis" {
  project     = var.project_id
  name        = "harness-googleapis"
  dns_name    = "googleapis.com."
  description = "Private Google Access: *.googleapis.com to private.googleapis.com."
  visibility  = "private"

  private_visibility_config {
    networks {
      network_url = google_compute_network.harness.id
    }
  }

  depends_on = [google_project_service.this]
}

resource "google_dns_record_set" "googleapis_private_a" {
  project      = var.project_id
  managed_zone = google_dns_managed_zone.googleapis.name
  name         = "private.googleapis.com."
  type         = "A"
  ttl          = 300
  rrdatas      = local.private_google_apis_ips
}

resource "google_dns_record_set" "googleapis_wildcard_cname" {
  project      = var.project_id
  managed_zone = google_dns_managed_zone.googleapis.name
  name         = "*.googleapis.com."
  type         = "CNAME"
  ttl          = 300
  rrdatas      = ["private.googleapis.com."]
}

# Task VMs: deny all egress except the proxy and Google APIs.

resource "google_compute_firewall" "task_deny_all_egress" {
  project     = var.project_id
  name        = "harness-task-deny-all-egress"
  network     = google_compute_network.harness.id
  description = "Task VMs: deny all egress not allowed by a higher-priority rule."
  direction   = "EGRESS"
  priority    = 65000

  target_service_accounts = [google_service_account.task_vm.email]
  destination_ranges      = ["0.0.0.0/0"]

  deny {
    protocol = "all"
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_firewall" "task_allow_proxy_egress" {
  project     = var.project_id
  name        = "harness-task-allow-proxy-egress"
  network     = google_compute_network.harness.id
  description = "Task VMs: allow egress to the proxy subnet on the proxy ports."
  direction   = "EGRESS"
  priority    = 1000

  target_service_accounts = [google_service_account.task_vm.email]
  destination_ranges      = [var.proxy_subnet_cidr]

  allow {
    protocol = "tcp"
    ports    = var.proxy_ports
  }
}

resource "google_compute_firewall" "task_allow_google_apis_egress" {
  project     = var.project_id
  name        = "harness-task-allow-google-apis-egress"
  network     = google_compute_network.harness.id
  description = "Task VMs: allow HTTPS to private.googleapis.com (Private Google Access)."
  direction   = "EGRESS"
  priority    = 1000

  target_service_accounts = [google_service_account.task_vm.email]
  destination_ranges      = [local.private_google_apis_cidr]

  allow {
    protocol = "tcp"
    ports    = ["443"]
  }
}

# Ingress. Everything not allowed here is dropped by the VPC's implied deny-ingress.

resource "google_compute_firewall" "proxy_allow_from_tasks" {
  project     = var.project_id
  name        = "harness-proxy-allow-from-tasks"
  network     = google_compute_network.harness.id
  description = "Proxy: allow task VMs on the proxy ports."
  direction   = "INGRESS"
  priority    = 1000

  source_service_accounts = [google_service_account.task_vm.email]
  target_service_accounts = [google_service_account.proxy.email]

  allow {
    protocol = "tcp"
    ports    = var.proxy_ports
  }
}

# Applies to every VM in the network: SSH only through IAP, which still requires
# IAM (roles/iap.tunnelResourceAccessor) on top of this rule.
resource "google_compute_firewall" "allow_iap_ssh" {
  project     = var.project_id
  name        = "harness-allow-iap-ssh"
  network     = google_compute_network.harness.id
  description = "SSH from IAP TCP forwarding only."
  direction   = "INGRESS"
  priority    = 1000

  source_ranges = [local.iap_source_cidr]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

# Cloud NAT for the proxy subnet only. The task subnet has no NAT, so even a task
# VM that slipped past the firewall would have no path to the internet.

resource "google_compute_address" "proxy_nat" {
  project      = var.project_id
  name         = "harness-proxy-nat"
  region       = var.region
  address_type = "EXTERNAL"
  network_tier = "PREMIUM"
  description  = "Static egress IP of the harness proxy (Cloud NAT)."

  depends_on = [google_project_service.this]
}

resource "google_compute_router" "harness" {
  project = var.project_id
  name    = "harness-router"
  region  = var.region
  network = google_compute_network.harness.id
}

resource "google_compute_router_nat" "proxy" {
  project = var.project_id
  name    = "harness-proxy-nat"
  router  = google_compute_router.harness.name
  region  = var.region

  nat_ip_allocate_option             = "MANUAL_ONLY"
  nat_ips                            = [google_compute_address.proxy_nat.self_link]
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"

  subnetwork {
    name                    = google_compute_subnetwork.proxy.id
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }

  # One proxy carries every task's connections, often to the same destination
  # (api.anthropic.com:443), so the default 64 ports per VM would run out.
  enable_dynamic_port_allocation      = true
  enable_endpoint_independent_mapping = false
  min_ports_per_vm                    = 1024
  max_ports_per_vm                    = 65536

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}
