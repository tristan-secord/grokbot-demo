variable "project_id" {
  description = "GCP project that hosts the Orca POC."
  type        = string
  default     = "spaces-poc-513618"
}

variable "region" {
  description = "GCP region for the subnet, router and NAT."
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "Zone for the Orca VM. Must be in var.region."
  type        = string
  default     = "us-central1-a"
}

variable "subnet_cidr" {
  description = "Primary range of the orca-poc subnet."
  type        = string
  default     = "10.60.0.0/24"
}

variable "machine_type" {
  description = "Machine type of the Orca VM."
  type        = string
  default     = "e2-standard-4"
}

variable "boot_disk_size_gb" {
  description = "Boot disk size (pd-balanced) in GB."
  type        = number
  default     = 50
}

variable "boot_image" {
  description = "Boot image or image family. The startup script expects Debian 12 (gcloud preinstalled)."
  type        = string
  default     = "debian-cloud/debian-12"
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
  description = "TCP port of orca-ide serve on the VM. Not 6768: that is the Orca desktop app's own default port, so a laptop running the app can't forward 6768 to the VM."
  type        = number
  default     = 16768
}

variable "orca_bind_address" {
  description = "Literal IP orca-ide serve binds to. 127.0.0.1 (loopback, reach it through an SSH port forward over IAP) is the safe default."
  type        = string
  default     = "127.0.0.1"

  validation {
    condition     = can(regex("^[0-9]{1,3}(\\.[0-9]{1,3}){3}$", var.orca_bind_address))
    error_message = "orca_bind_address must be a literal IPv4 address; Orca refuses hostnames."
  }
}

variable "orca_allow_public_clients" {
  description = "Pass --allow-public instead of --refuse-public. IAP tunnel traffic arrives from 35.235.240.0/20, a public range, so a direct `gcloud compute start-iap-tunnel` to a non-loopback bind needs this. Keep false with the loopback default."
  type        = bool
  default     = false
}

variable "orca_cloud_egress" {
  description = "Allow HTTPS egress to Orca Cloud (login.onorca.dev, connector.orca.dev, connector.onorca.dev) so the server can sign in and receive Slack/GitHub/Linear/webhook events. Set false to cut the server off from Orca Cloud again."
  type        = bool
  default     = true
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

variable "gh_version" {
  description = "GitHub CLI release installed from github.com/cli/cli."
  type        = string
  default     = "2.106.1"
}

variable "gh_sha256" {
  description = "sha256 of gh_<gh_version>_linux_amd64.tar.gz (from the release's checksums file)."
  type        = string
  default     = "1bbab1a7006c882dcfb729ea48dd592958b0a681b38da26692018f941955266d"

  validation {
    condition     = can(regex("^[0-9a-f]{64}$", var.gh_sha256))
    error_message = "gh_sha256 must be 64 lowercase hex characters."
  }
}

variable "developers" {
  description = "Human users of the Orca POC, as user name => { google_account = \"user:name@domain\", github_login = optional GitHub login }. The user name is used in per-user resource names, e.g. the <users_name>-bot-status-updates bucket (ENG-53). Set in developers.auto.tfvars (committed); adding a user is a pull request."
  type = map(object({
    google_account = string
    github_login   = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for k in keys(var.developers) : can(regex("^[a-z0-9]([a-z0-9-]{0,42}[a-z0-9])?$", k))])
    error_message = "Each user name must be 1-44 characters of lowercase letters, digits and hyphens, and start and end with a letter or digit, so <users_name>-bot-status-updates is a valid bucket name (63 characters at most)."
  }

  validation {
    condition     = alltrue([for d in values(var.developers) : can(regex("^user:[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", d.google_account))])
    error_message = "Each google_account must be a Google account in IAM member form, \"user:name@domain\"."
  }

  validation {
    condition     = alltrue([for d in values(var.developers) : d.github_login == null || can(regex("^[A-Za-z0-9](-?[A-Za-z0-9]){0,38}$", d.github_login))])
    error_message = "Each github_login, when set, must be a valid GitHub login (1-39 letters, digits or single hyphens)."
  }
}
