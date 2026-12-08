# Global network firewall policy for orca-poc-vpc. Evaluated before VPC
# firewall rules (see network.tf), so it is the only thing that decides traffic
# for the VM. Egress allow rules match FQDNs (Cloud NGFW Standard FQDN objects);
# everything else is denied by the lowest-priority rule. See README.md
# "Egress allowlist" for what this does and does not guarantee.

locals {
  # HTTPS only (tcp:443).
  egress_fqdns_https = [
    # Anthropic API (Claude Code).
    "api.anthropic.com",
    # GitHub: git over HTTPS, API, archives, release downloads (Orca and gh
    # tarballs redirect to the githubusercontent hosts).
    "github.com",
    "api.github.com",
    "codeload.github.com",
    "objects.githubusercontent.com",
    "release-assets.githubusercontent.com",
    # npm registry (Claude Code and its platform package).
    "registry.npmjs.org",
    # Node.js release tarball.
    "nodejs.org",
    # Linear API.
    "api.linear.app",
    # Slack Web API and Socket Mode websockets.
    "slack.com",
    "api.slack.com",
    "wss-primary.slack.com",
    "wss-backup.slack.com",
  ]

  # Debian and Google package repositories for OS security updates (tcp:80 and 443).
  egress_fqdns_os_packages = [
    "deb.debian.org",
    "security.debian.org",
    "packages.cloud.google.com",
  ]

  iap_range = "35.235.240.0/20"
}

resource "google_compute_network_firewall_policy" "this" {
  project     = var.project_id
  name        = "orca-poc-fw-policy"
  description = "orca-poc: IAP ingress, FQDN egress allowlist, deny everything else."

  depends_on = [google_project_service.this]
}

resource "google_compute_network_firewall_policy_association" "this" {
  project           = var.project_id
  name              = "orca-poc-fw-policy-vpc"
  firewall_policy   = google_compute_network_firewall_policy.this.name
  attachment_target = google_compute_network.this.id
}

# Ingress: SSH and the Orca port from Identity-Aware Proxy TCP forwarding only.
resource "google_compute_network_firewall_policy_rule" "allow_iap_ingress" {
  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "orca-poc-allow-iap-ingress"
  description     = "SSH and Orca from IAP TCP forwarding."
  priority        = 1000
  direction       = "INGRESS"
  action          = "allow"
  enable_logging  = true

  target_service_accounts = [google_service_account.vm.email]

  match {
    src_ip_ranges = [local.iap_range]

    layer4_configs {
      ip_protocol = "tcp"
      ports       = ["22", tostring(var.orca_port)]
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "deny_all_ingress" {
  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "orca-poc-deny-all-ingress"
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

# Egress: Google APIs through the Private Google Access VIP (no FQDN needed).
resource "google_compute_network_firewall_policy_rule" "allow_google_apis_egress" {
  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "orca-poc-allow-googleapis-private"
  description     = "Secret Manager, Logging, Monitoring, GCS via private.googleapis.com."
  priority        = 1050
  direction       = "EGRESS"
  action          = "allow"
  enable_logging  = true

  target_service_accounts = [google_service_account.vm.email]

  match {
    dest_ip_ranges = ["199.36.153.8/30"]

    layer4_configs {
      ip_protocol = "tcp"
      ports       = ["443"]
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "allow_fqdn_https_egress" {
  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "orca-poc-allow-fqdn-https"
  description     = "HTTPS to the allowlisted FQDNs (Anthropic, GitHub, npm, Node.js, Linear, Slack)."
  priority        = 1100
  direction       = "EGRESS"
  action          = "allow"
  enable_logging  = true

  target_service_accounts = [google_service_account.vm.email]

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
  rule_name       = "orca-poc-allow-fqdn-os-packages"
  description     = "HTTP/HTTPS to Debian and Google package repositories for OS updates."
  priority        = 1200
  direction       = "EGRESS"
  action          = "allow"
  enable_logging  = true

  target_service_accounts = [google_service_account.vm.email]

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
  rule_name       = "orca-poc-deny-all-egress"
  description     = "Deny all other egress."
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
