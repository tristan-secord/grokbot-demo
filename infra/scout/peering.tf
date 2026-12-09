# How dev and Org VMs reach Scout. Each client VPC in var.client_vpcs is peered
# with scout-vpc (both halves are created here, so infra/orca-poc is not edited),
# and, when the client VPC's own firewall policy ends in a deny-all egress, a rule
# is added to that policy that allows egress to Scout's internal load balancer
# address on the Orca port only. Peering exchanges subnet routes only; no custom
# routes, no DNS. Scout's own policy (firewall.tf) still allows ingress only from
# var.client_source_ranges and denies all egress into the client VPCs.
#
# See README.md "Reaching Scout from other VMs" for the alternatives considered.

locals {
  client_vpcs = { for c in var.client_vpcs : c.network => c }
}

data "google_compute_network" "client" {
  for_each = local.client_vpcs

  project = var.project_id
  name    = each.key
}

resource "google_compute_network_peering" "scout_to_client" {
  for_each = local.client_vpcs

  name         = "scout-to-${each.key}"
  network      = google_compute_network.this.self_link
  peer_network = data.google_compute_network.client[each.key].self_link
}

resource "google_compute_network_peering" "client_to_scout" {
  for_each = local.client_vpcs

  name         = "${each.key}-to-scout"
  network      = data.google_compute_network.client[each.key].self_link
  peer_network = google_compute_network.this.self_link

  # GCP rejects concurrent peering operations on the same network.
  depends_on = [google_compute_network_peering.scout_to_client]
}

resource "google_compute_network_firewall_policy_rule" "client_allow_scout_egress" {
  for_each = { for k, c in local.client_vpcs : k => c if c.firewall_policy != null }

  project         = var.project_id
  firewall_policy = each.value.firewall_policy
  rule_name       = "scout-allow-egress-to-scout"
  description     = "Managed by infra/scout: allow egress to the Scout internal load balancer on the Orca port."
  priority        = each.value.egress_rule_priority
  direction       = "EGRESS"
  action          = "allow"
  enable_logging  = true

  match {
    dest_ip_ranges = ["${google_compute_address.ilb.address}/32"]

    layer4_configs {
      ip_protocol = "tcp"
      ports       = [tostring(var.orca_port)]
    }
  }
}
