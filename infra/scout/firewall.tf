# Global network firewall policy for scout-vpc, evaluated before VPC firewall
# rules (network.tf), so it alone decides traffic for the Scout VM.
#
# Ingress: the Orca port from var.client_source_ranges (dev and Org VMs) and from
# Google's load-balancer health checkers; SSH from IAP only when var.allow_iap_ssh (default false).
# Egress: api.anthropic.com, Google APIs (Private Google Access VIP), and the
# hosts the startup script installs from; everything else is denied. See
# README.md "Egress allowlist" for what this does and does not guarantee.

locals {
  # HTTPS only (tcp:443).
  egress_fqdns_https = [
    # Anthropic API: the Researcher bot's only runtime destination. Hosted web
    # search and web fetch run on Anthropic's side, behind this same host.
    "api.anthropic.com",
    # Orca release tarball (github.com redirects to the githubusercontent hosts).
    "github.com",
    "objects.githubusercontent.com",
    "release-assets.githubusercontent.com",
    # npm registry (Claude Code and its platform package).
    "registry.npmjs.org",
    # Node.js release tarball.
    "nodejs.org",
  ]

  # Debian and Google package repositories (git, libatomic1, nftables, security
  # updates), tcp:80 and 443.
  egress_fqdns_os_packages = [
    "deb.debian.org",
    "security.debian.org",
    "packages.cloud.google.com",
  ]

  iap_range = "35.235.240.0/20"

  # Google Cloud load-balancer and autohealing health-check probes.
  health_check_ranges = ["35.191.0.0/16", "130.211.0.0/22"]
}

resource "google_compute_network_firewall_policy" "this" {
  project     = var.project_id
  name        = "scout-fw-policy"
  description = "scout: ingress from client VMs and health checks (IAP SSH only if enabled); egress to api.anthropic.com, Google APIs and install mirrors; deny everything else."

  depends_on = [google_project_service.this]
}

resource "google_compute_network_firewall_policy_association" "this" {
  project           = var.project_id
  name              = "scout-fw-policy-vpc"
  firewall_policy   = google_compute_network_firewall_policy.this.name
  attachment_target = google_compute_network.this.id
}

# --- Ingress -----------------------------------------------------------------

resource "google_compute_network_firewall_policy_rule" "allow_clients_ingress" {
  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "scout-allow-clients-ingress"
  description     = "Orca port from the dev and Org VM ranges (var.client_source_ranges)."
  priority        = 1000
  direction       = "INGRESS"
  action          = "allow"
  enable_logging  = true

  target_service_accounts = [google_service_account.scout.email]

  match {
    src_ip_ranges = var.client_source_ranges

    layer4_configs {
      ip_protocol = "tcp"
      ports       = [tostring(var.orca_port)]
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "allow_health_check_ingress" {
  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "scout-allow-health-check-ingress"
  description     = "Orca port from Google health checkers (internal load balancer and autohealing)."
  priority        = 1010
  direction       = "INGRESS"
  action          = "allow"
  enable_logging  = true

  target_service_accounts = [google_service_account.scout.email]

  match {
    src_ip_ranges = local.health_check_ranges

    layer4_configs {
      ip_protocol = "tcp"
      ports       = [tostring(var.orca_port)]
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "allow_iap_ssh_ingress" {
  count = var.allow_iap_ssh ? 1 : 0

  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "scout-allow-iap-ssh"
  description     = "SSH from IAP TCP forwarding (pairing and checks)."
  priority        = 1020
  direction       = "INGRESS"
  action          = "allow"
  enable_logging  = true

  target_service_accounts = [google_service_account.scout.email]

  match {
    src_ip_ranges = [local.iap_range]

    layer4_configs {
      ip_protocol = "tcp"
      ports       = ["22"]
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "deny_all_ingress" {
  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "scout-deny-all-ingress"
  description     = "Deny all other ingress."
  priority        = 64000
  direction       = "INGRESS"
  action          = "deny"
  enable_logging  = true

  match {
    src_ip_ranges = ["0.0.0.0/0"]

    layer4_configs {
      ip_protocol = "all"
    }
  }
}

# --- Egress ------------------------------------------------------------------

# Google APIs through the Private Google Access VIP (no FQDN needed).
resource "google_compute_network_firewall_policy_rule" "allow_google_apis_egress" {
  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "scout-allow-googleapis-private"
  description     = "Secret Manager, Logging, Monitoring via private.googleapis.com."
  priority        = 1050
  direction       = "EGRESS"
  action          = "allow"
  enable_logging  = true

  target_service_accounts = [google_service_account.scout.email]

  match {
    dest_ip_ranges = [local.private_googleapis_cidr]

    layer4_configs {
      ip_protocol = "tcp"
      ports       = ["443"]
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "allow_fqdn_https_egress" {
  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "scout-allow-fqdn-https"
  description     = "HTTPS to api.anthropic.com and the install hosts (GitHub release assets, npm, Node.js)."
  priority        = 1100
  direction       = "EGRESS"
  action          = "allow"
  enable_logging  = true

  target_service_accounts = [google_service_account.scout.email]

  match {
    dest_fqdns = local.egress_fqdns_https

    layer4_configs {
      ip_protocol = "tcp"
      ports       = ["443"]
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "allow_fqdn_os_packages_egress" {
  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "scout-allow-fqdn-os-packages"
  description     = "HTTP/HTTPS to Debian and Google package repositories."
  priority        = 1200
  direction       = "EGRESS"
  action          = "allow"
  enable_logging  = true

  target_service_accounts = [google_service_account.scout.email]

  match {
    dest_fqdns = local.egress_fqdns_os_packages

    layer4_configs {
      ip_protocol = "tcp"
      ports       = ["80", "443"]
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "deny_all_egress" {
  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "scout-deny-all-egress"
  description     = "Deny all other egress, including into peered client VPCs."
  priority        = 65000
  direction       = "EGRESS"
  action          = "deny"
  enable_logging  = true

  match {
    dest_ip_ranges = ["0.0.0.0/0"]

    layer4_configs {
      ip_protocol = "all"
    }
  }
}
