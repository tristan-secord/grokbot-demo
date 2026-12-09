# Scout: one Spot VM in a regional managed instance group, behind an internal
# passthrough TCP load balancer on a reserved internal address. The group
# recreates the VM when Spot preempts it (Compute Engine stops it; the group
# recreates it from the template) or when autohealing finds the Orca port
# closed; clients keep dialling the same load-balancer address.

locals {
  images_dir = "${path.module}/../../images/scout"
}

resource "google_compute_address" "ilb" {
  project      = var.project_id
  name         = "scout-ilb"
  region       = var.region
  subnetwork   = google_compute_subnetwork.this.id
  address_type = "INTERNAL"
  purpose      = "GCE_ENDPOINT"
  description  = "Internal load-balancer address of Scout's Orca server."
}

resource "google_compute_instance_template" "this" {
  project      = var.project_id
  name_prefix  = "scout-"
  machine_type = var.machine_type
  description  = "Scout Researcher VM (Spot)."

  disk {
    source_image = var.boot_image
    disk_size_gb = var.boot_disk_size_gb
    disk_type    = "pd-balanced"
    boot         = true
    auto_delete  = true
    labels       = local.labels
  }

  # No access_config block: no external IP.
  network_interface {
    subnetwork = google_compute_subnetwork.this.id
  }

  scheduling {
    provisioning_model  = "SPOT"
    preemptible         = true
    automatic_restart   = false
    on_host_maintenance = "TERMINATE"
    # STOP, not DELETE: GCP rejects a MIG whose template uses DELETE ("Spot
    # virtual machines with termination action set to DELETE cannot be used
    # with Managed Instance Groups."). The group recreates stopped Spot VMs.
    instance_termination_action = "STOP"
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  service_account {
    email  = google_service_account.scout.email
    scopes = ["cloud-platform"]
  }

  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "TRUE"
    serial-port-enable     = "FALSE"

    startup-script = file("${local.images_dir}/startup.sh")

    scout-load-secrets-script   = file("${local.images_dir}/scout-load-secrets.sh")
    scout-block-metadata-script = file("${local.images_dir}/scout-block-metadata.sh")
    scout-pair-script           = file("${local.images_dir}/scout-pair.sh")
    scout-systemd-unit          = file("${local.images_dir}/orca.service")
    # ENV=secret-id lines read by scout-load-secrets. Scout holds this one secret only.
    scout-secret-ids = "ANTHROPIC_API_KEY=${google_secret_manager_secret.anthropic_api_key.secret_id}\n"

    scout-orca-version        = var.orca_version
    scout-orca-sha256         = var.orca_sha256
    scout-orca-port           = tostring(var.orca_port)
    scout-ilb-address         = google_compute_address.ilb.address
    scout-node-version        = var.node_version
    scout-node-sha256         = var.node_sha256
    scout-claude-code-version = var.claude_code_version
  }

  labels = local.labels

  lifecycle {
    create_before_destroy = true
  }
}

# TCP: the probe only needs the handshake, so Orca's --refuse-public (health
# checkers come from public Google ranges) does not affect it.
resource "google_compute_region_health_check" "orca" {
  project = var.project_id
  name    = "scout-orca"
  region  = var.region

  check_interval_sec  = 10
  timeout_sec         = 5
  healthy_threshold   = 2
  unhealthy_threshold = 3

  tcp_health_check {
    port = var.orca_port
  }

  log_config {
    enable = true
  }

  depends_on = [google_project_service.this]
}

resource "google_compute_region_instance_group_manager" "this" {
  project            = var.project_id
  name               = "scout-mig"
  region             = var.region
  base_instance_name = "scout"
  target_size        = var.instance_count

  # ANY lets the group put the Spot VM in whichever zone has capacity.
  distribution_policy_zones        = var.zones
  distribution_policy_target_shape = "ANY"

  version {
    instance_template = google_compute_instance_template.this.self_link_unique
  }

  named_port {
    name = "orca"
    port = var.orca_port
  }

  # First boot downloads Orca, Node.js and Claude Code; give it time before
  # autohealing replaces the VM.
  auto_healing_policies {
    health_check      = google_compute_region_health_check.orca.id
    initial_delay_sec = 900
  }

  update_policy {
    type                         = "PROACTIVE"
    minimal_action               = "REPLACE"
    instance_redistribution_type = "NONE" # required with target shape ANY
    max_surge_fixed              = length(var.zones)
    max_unavailable_fixed        = 0
  }

  # The startup script needs outbound access and its secret readable on first boot.
  depends_on = [
    google_compute_router_nat.this,
    google_compute_network_firewall_policy_association.this,
    google_compute_network_firewall_policy_rule.allow_google_apis_egress,
    google_compute_network_firewall_policy_rule.allow_fqdn_https_egress,
    google_compute_network_firewall_policy_rule.allow_fqdn_os_packages_egress,
    google_compute_network_firewall_policy_rule.allow_health_check_ingress,
    google_dns_record_set.googleapis_cname,
    google_secret_manager_secret_iam_member.scout_anthropic_api_key_accessor,
    google_project_iam_member.scout_log_writer,
  ]
}

resource "google_compute_region_backend_service" "orca" {
  project               = var.project_id
  name                  = "scout-orca"
  region                = var.region
  protocol              = "TCP"
  load_balancing_scheme = "INTERNAL"
  health_checks         = [google_compute_region_health_check.orca.id]

  backend {
    group          = google_compute_region_instance_group_manager.this.instance_group
    balancing_mode = "CONNECTION"
  }
}

resource "google_compute_forwarding_rule" "orca" {
  project               = var.project_id
  name                  = "scout-orca"
  region                = var.region
  load_balancing_scheme = "INTERNAL"
  ip_protocol           = "TCP"
  ip_address            = google_compute_address.ilb.address
  ports                 = [tostring(var.orca_port)]
  network               = google_compute_network.this.id
  subnetwork            = google_compute_subnetwork.this.id
  backend_service       = google_compute_region_backend_service.orca.id
}
