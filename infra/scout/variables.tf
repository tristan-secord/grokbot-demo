variable "project_id" {
  description = "GCP project that hosts Scout."
  type        = string
  default     = "spaces-poc-513618"
}

variable "region" {
  description = "GCP region for the subnet, router, NAT, instance group and internal load balancer."
  type        = string
  default     = "us-central1"
}

variable "zones" {
  description = "Zones the regional managed instance group may place the Spot VM in. More zones give Spot more places to find capacity. All must be in var.region."
  type        = list(string)
  default     = ["us-central1-a", "us-central1-b", "us-central1-c", "us-central1-f"]

  validation {
    condition     = length(var.zones) > 0
    error_message = "zones must name at least one zone."
  }
}

variable "subnet_cidr" {
  description = "Primary range of scout-subnet. Must not overlap any client VPC it is peered with (orca-poc-subnet is 10.60.0.0/24; the harness uses 10.20.0.0/16)."
  type        = string
  default     = "10.61.0.0/24"
}

variable "instance_count" {
  description = "Target size of the Scout managed instance group. At least 1; the group recreates a preempted Spot VM to keep this many running."
  type        = number
  default     = 1

  validation {
    condition     = var.instance_count >= 1
    error_message = "instance_count must be at least 1."
  }
}

variable "machine_type" {
  description = "Machine type of the Scout VM. Small: Scout runs one Researcher bot and only talks to api.anthropic.com."
  type        = string
  default     = "e2-medium"
}

variable "boot_disk_size_gb" {
  description = "Boot disk size (pd-balanced) in GB. When the group recreates a preempted VM, it builds a new boot disk from the image."
  type        = number
  default     = 20
}

variable "boot_image" {
  description = "Boot image or image family. The startup script expects Debian 12 (gcloud preinstalled)."
  type        = string
  default     = "debian-cloud/debian-12"
}

variable "client_source_ranges" {
  description = "Source CIDRs allowed to reach Scout's Orca port (dev and Org VM subnets). Each range must also be reachable over the network: it must sit in a VPC listed in client_vpcs (or one otherwise connected to scout-vpc). Default: orca-poc-subnet, the subnet of the current dev VM orca-poc-vm."
  type        = list(string)
  default     = ["10.60.0.0/24"]

  validation {
    condition     = alltrue([for r in var.client_source_ranges : can(cidrhost(r, 0))]) && !contains(var.client_source_ranges, "0.0.0.0/0")
    error_message = "client_source_ranges must be CIDR ranges and must not include 0.0.0.0/0."
  }
}

variable "client_vpcs" {
  description = "Client VPCs (in var.project_id) peered with scout-vpc. firewall_policy, when set, names the client VPC's global network firewall policy; an egress rule is added to it that allows its VMs to reach Scout's internal load balancer on the Orca port (needed when that policy ends in a deny-all egress, as orca-poc-fw-policy does). egress_rule_priority must be unused in that policy."
  type = list(object({
    network              = string
    firewall_policy      = optional(string)
    egress_rule_priority = optional(number, 1300)
  }))
  default = [
    { network = "orca-poc-vpc", firewall_policy = "orca-poc-fw-policy" },
  ]
}

variable "allow_iap_ssh" {
  description = "Allow SSH (tcp:22) from Identity-Aware Proxy TCP forwarding (35.235.240.0/20). Off by default so ingress is only from client_source_ranges (and health checkers). Set true temporarily for pairing and the checks in README.md, then set it back. IAP also requires IAM (roles/iap.tunnelResourceAccessor)."
  type        = bool
  default     = false
}

variable "orca_version" {
  description = "Orca release (without the leading v) whose orca-server-linux-x64.tar.gz is installed."
  type        = string
  default     = "1.4.299"

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+$", var.orca_version))
    error_message = "orca_version must look like 1.4.299."
  }
}

variable "orca_sha256" {
  description = "sha256 of orca-server-linux-x64.tar.gz for orca_version. The startup script refuses to install on mismatch."
  type        = string
  default     = "76dd881e536d2d4ea5355f6ed7299538424cd43b6ce6bd13c7386117ea0eb53d"

  validation {
    condition     = can(regex("^[0-9a-f]{64}$", var.orca_sha256))
    error_message = "orca_sha256 must be 64 lowercase hex characters."
  }
}

variable "orca_port" {
  description = "TCP port of orca-ide serve on the VM and of the internal load balancer. Same as orca-poc (not 6768, the desktop app's default)."
  type        = number
  default     = 16768
}

variable "node_version" {
  description = "Node.js release installed from nodejs.org for Claude Code (needs Node 22 or newer)."
  type        = string
  default     = "26.14.0"
}

variable "node_sha256" {
  description = "sha256 of node-v<node_version>-linux-x64.tar.gz (from nodejs.org SHASUMS256.txt)."
  type        = string
  default     = "a7fa9204c3f21869de0e3e6658ad8fbd119ade99de373d5791c3b72a7f34341c"

  validation {
    condition     = can(regex("^[0-9a-f]{64}$", var.node_sha256))
    error_message = "node_sha256 must be 64 lowercase hex characters."
  }
}

variable "claude_code_version" {
  description = "@anthropic-ai/claude-code version installed with npm."
  type        = string
  default     = "2.1.332"
}
