locals {
  images_dir = "${path.module}/../../images/orca-poc"
}

resource "google_compute_instance" "orca" {
  project      = var.project_id
  name         = "orca-poc-vm"
  zone         = var.zone
  machine_type = var.machine_type

  allow_stopping_for_update = true
  resource_policies         = [google_compute_resource_policy.overnight_off.id]

  boot_disk {
    initialize_params {
      image  = var.boot_image
      size   = var.boot_disk_size_gb
      type   = "pd-balanced"
      labels = local.labels
    }
  }

  # No access_config block: no external IP.
  network_interface {
    subnetwork = google_compute_subnetwork.this.id
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  service_account {
    email  = google_service_account.vm.email
    scopes = ["cloud-platform"]
  }

  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "TRUE"
    serial-port-enable     = "FALSE"

    startup-script = file("${local.images_dir}/startup.sh")

    orca-poc-load-secrets-script = file("${local.images_dir}/orca-poc-load-secrets.sh")
    orca-poc-pair-script         = file("${local.images_dir}/orca-poc-pair.sh")
    orca-poc-systemd-unit        = file("${local.images_dir}/orca.service")
    orca-poc-secret-ids = join("", [
      for s in values(local.secrets) : "${join(",", s.env)}=${s.id}\n"
    ])

    orca-poc-orca-version        = var.orca_version
    orca-poc-orca-sha256         = var.orca_sha256
    orca-poc-orca-port           = tostring(var.orca_port)
    orca-poc-orca-bind           = var.orca_bind_address
    orca-poc-orca-public-flag    = var.orca_allow_public_clients ? "--allow-public" : "--refuse-public"
    orca-poc-node-version        = var.node_version
    orca-poc-node-sha256         = var.node_sha256
    orca-poc-claude-code-version = var.claude_code_version
    orca-poc-gh-version          = var.gh_version
    orca-poc-gh-sha256           = var.gh_sha256
  }

  # The startup script needs outbound access and its secrets readable on first boot.
  depends_on = [
    google_compute_router_nat.this,
    google_compute_network_firewall_policy_association.this,
    google_compute_network_firewall_policy_rule.allow_google_apis_egress,
    google_compute_network_firewall_policy_rule.allow_fqdn_https_egress,
    google_dns_record_set.googleapis_cname,
    google_secret_manager_secret_iam_member.vm_accessor,
    google_project_iam_member.vm,
  ]
}
