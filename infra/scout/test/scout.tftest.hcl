# Offline, with a mocked provider (Terraform 1.11+ for override_during):
#   terraform -chdir=infra/scout init -backend=false
#   terraform -chdir=infra/scout test -test-directory=test
# Checks the plan's shape only: nothing here proves GCP enforces it. The live
# checks (curl to api.anthropic.com and example.com, metadata from the orca
# user) are in README.md "Verify".
mock_provider "google" {}

override_resource {
  target          = google_service_account.scout
  override_during = plan
  values = {
    email  = "scout-vm@spaces-poc-513618.iam.gserviceaccount.com"
    member = "serviceAccount:scout-vm@spaces-poc-513618.iam.gserviceaccount.com"
  }
}

override_resource {
  target          = google_compute_address.ilb
  override_during = plan
  values = {
    address = "10.61.0.10"
  }
}

override_resource {
  target          = google_compute_network.this
  override_during = plan
  values = {
    id        = "projects/spaces-poc-513618/global/networks/scout-vpc"
    self_link = "https://www.googleapis.com/compute/v1/projects/spaces-poc-513618/global/networks/scout-vpc"
  }
}

override_data {
  target = data.google_compute_network.client
  values = {
    self_link = "https://www.googleapis.com/compute/v1/projects/spaces-poc-513618/global/networks/orca-poc-vpc"
  }
}

run "spot_mig_behind_internal_lb" {
  command = plan

  assert {
    condition     = google_compute_instance_template.this.scheduling[0].provisioning_model == "SPOT" && google_compute_instance_template.this.scheduling[0].instance_termination_action == "STOP"
    error_message = "The Scout VM must be Spot with termination action STOP; GCP rejects DELETE in a managed instance group."
  }

  assert {
    condition     = google_compute_region_instance_group_manager.this.target_size == 1
    error_message = "The managed instance group runs one VM by default."
  }

  assert {
    condition     = length(google_compute_instance_template.this.network_interface[0].access_config) == 0
    error_message = "The Scout VM must have no external IP."
  }

  assert {
    condition     = google_compute_forwarding_rule.orca.load_balancing_scheme == "INTERNAL" && google_compute_forwarding_rule.orca.ip_address == "10.61.0.10" && google_compute_address.ilb.address_type == "INTERNAL"
    error_message = "Clients reach Scout through an internal load balancer on a reserved internal address."
  }
}

run "egress_allowlist_and_default_deny" {
  command = plan

  assert {
    condition     = contains(google_compute_network_firewall_policy_rule.allow_fqdn_https_egress.match[0].dest_fqdns, "api.anthropic.com")
    error_message = "api.anthropic.com must be allowed."
  }

  assert {
    condition = alltrue([
      for f in concat(
        google_compute_network_firewall_policy_rule.allow_fqdn_https_egress.match[0].dest_fqdns,
        google_compute_network_firewall_policy_rule.allow_fqdn_os_packages_egress.match[0].dest_fqdns,
      ) : !contains(["example.com", "api.github.com", "api.linear.app", "slack.com", "api.slack.com", "www.googleapis.com", "login.onorca.dev", "connector.orca.dev"], f)
    ])
    error_message = "Scout must not allow GitHub API, Linear, Slack, Orca Cloud or example.com."
  }

  assert {
    condition = (
      google_compute_network_firewall_policy_rule.deny_all_egress.action == "deny" &&
      google_compute_network_firewall_policy_rule.deny_all_egress.priority == 65000 &&
      toset(google_compute_network_firewall_policy_rule.deny_all_egress.match[0].dest_ip_ranges) == toset(["0.0.0.0/0"])
    )
    error_message = "Everything else must be denied."
  }

  assert {
    condition     = google_compute_network.this.network_firewall_policy_enforcement_order == "BEFORE_CLASSIC_FIREWALL"
    error_message = "The policy must be evaluated before VPC firewall rules."
  }
}

run "ingress_only_from_client_ranges" {
  command = plan

  variables {
    client_source_ranges = ["10.60.0.0/24", "10.70.0.0/24"]
  }

  assert {
    condition     = toset(google_compute_network_firewall_policy_rule.allow_clients_ingress.match[0].src_ip_ranges) == toset(["10.60.0.0/24", "10.70.0.0/24"])
    error_message = "The Orca port is open only to client_source_ranges."
  }

  assert {
    condition     = google_compute_network_firewall_policy_rule.deny_all_ingress.action == "deny"
    error_message = "All other ingress is denied."
  }

  assert {
    condition     = toset(google_compute_network_firewall_policy_rule.client_allow_scout_egress["orca-poc-vpc"].match[0].dest_ip_ranges) == toset(["10.61.0.10/32"])
    error_message = "The client VPC's egress rule allows only the Scout load-balancer address."
  }

  assert {
    condition     = length(google_compute_network_peering.scout_to_client) == 1 && length(google_compute_network_peering.client_to_scout) == 1
    error_message = "scout-vpc is peered with orca-poc-vpc in both directions."
  }
}

run "rejects_open_ingress" {
  command = plan

  variables {
    client_source_ranges = ["0.0.0.0/0"]
  }

  expect_failures = [var.client_source_ranges]
}

run "only_the_anthropic_secret" {
  command = plan

  assert {
    condition     = google_secret_manager_secret.anthropic_api_key.secret_id == "scout-anthropic-api-key" && strcontains(google_compute_instance_template.this.metadata["scout-secret-ids"], "ANTHROPIC_API_KEY=scout-anthropic-api-key") && length(split("\n", trimspace(google_compute_instance_template.this.metadata["scout-secret-ids"]))) == 1
    error_message = "Scout holds only scout-anthropic-api-key."
  }

  assert {
    condition     = google_compute_instance_template.this.service_account[0].email == google_service_account.scout.email
    error_message = "The VM runs as the scout-vm service account from identity.tf."
  }
}

run "iap_ssh_off_by_default" {
  command = plan

  assert {
    condition     = length(google_compute_network_firewall_policy_rule.allow_iap_ssh_ingress) == 0
    error_message = "IAP SSH ingress must be off unless allow_iap_ssh is set."
  }
}

run "iap_ssh_when_enabled" {
  command = plan

  variables {
    allow_iap_ssh = true
  }

  assert {
    condition     = length(google_compute_network_firewall_policy_rule.allow_iap_ssh_ingress) == 1 && toset(google_compute_network_firewall_policy_rule.allow_iap_ssh_ingress[0].match[0].src_ip_ranges) == toset(["35.235.240.0/20"])
    error_message = "allow_iap_ssh = true opens tcp:22 from the IAP range only."
  }
}

# The unit's PATH (/etc/orca/orca.env) has no /usr/sbin, where Debian 12 puts
# nft; the metadata block must not depend on it.
run "metadata_block_uses_absolute_nft" {
  command = plan

  assert {
    condition     = strcontains(google_compute_instance_template.this.metadata["scout-block-metadata-script"], "NFT=/usr/sbin/nft") && !strcontains(google_compute_instance_template.this.metadata["scout-block-metadata-script"], "command -v nft")
    error_message = "scout-block-metadata must run /usr/sbin/nft by absolute path."
  }

  assert {
    condition     = strcontains(google_compute_instance_template.this.metadata["startup-script"], "[[ -x /usr/sbin/nft ]] || fatal")
    error_message = "startup.sh must fail loudly if /usr/sbin/nft is missing after the install step."
  }
}
