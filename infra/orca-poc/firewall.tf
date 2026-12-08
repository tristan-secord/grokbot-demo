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

  # Orca Cloud (stablyai/orca v1.4.299), HTTPS only, for Slack/GitHub/Linear/
  # webhook events and sign-in. Orca's own hosts; see README "Orca Cloud egress".
  # Gated by var.orca_cloud_egress. Telemetry (PostHog), updates, share/artifacts
  # (share.onorca.dev), mobile push (push.onorca.dev) and the mobile relay
  # (relay.onorca.dev, *.relay.onorca.dev) stay blocked.
  egress_fqdns_orca_cloud = [
    # Sign-in (`orca auth login` device code), token refresh, and the
    # connector-token mint (src/main/orca-profiles/cloud-auth/profile-cloud-auth-config.ts,
    # PRODUCTION_API_BASE_URL).
    "login.onorca.dev",
    # The connector: hello, long-poll for Slack/GitHub/Linear/webhook requests,
    # acks, events, replies, and the Connect flows
    # (src/main/connector-cloud/connector-origin.ts, DEFAULT_CONNECTOR_ORIGIN).
    # Plain HTTPS long-poll; an optional wake websocket falls back to polling.
    "connector.orca.dev",
    # Older name of the same connector, still served for hosts that default to it
    # (comment in connector-origin.ts).
    "connector.onorca.dev",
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

# Orca Cloud, kept in its own rule so it can be switched off alone. Priority 1150
# is unique in the policy (1000 and 1050 are IAP ingress and Private Google
# Access, 1100 and 1200 the other FQDN rules).
resource "google_compute_network_firewall_policy_rule" "allow_fqdn_orca_cloud_egress" {
  count = var.orca_cloud_egress ? 1 : 0

  project         = var.project_id
  firewall_policy = google_compute_network_firewall_policy.this.name
  rule_name       = "orca-poc-allow-fqdn-orca-cloud"
  description     = "HTTPS to Orca Cloud (login.onorca.dev, connector.orca.dev, connector.onorca.dev) for sign-in and connector events."
  priority        = 1150
  direction       = "EGRESS"
  action          = "allow"
  enable_logging  = true

  target_service_accounts = [google_service_account.vm.email]

  match {
    dest_fqdns = local.egress_fqdns_orca_cloud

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
