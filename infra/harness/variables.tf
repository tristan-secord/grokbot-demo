variable "project_id" {
  description = "GCP project that hosts the harness."
  type        = string
  default     = "spaces-poc-513618"
}

variable "region" {
  description = "GCP region for the buckets and the Firestore database. Must be a single region valid for both Cloud Storage and Firestore."
  type        = string
  default     = "us-central1"
}

variable "firestore_database_id" {
  description = "Firestore database id for the session locks, ticket locks and ticket records. A named database avoids clashing with an existing (default) database in the project."
  type        = string
  default     = "harness"
}

variable "task_subnet_cidr" {
  description = "Primary range of the task-VM subnet. Sized for the 100-task cap plus a warm pool."
  type        = string
  default     = "10.20.0.0/22"
}

variable "proxy_subnet_cidr" {
  description = "Primary range of the proxy subnet. Only this subnet is NATed, and task VMs may only egress to it (and to Google APIs)."
  type        = string
  default     = "10.20.8.0/26"
}

variable "proxy_ports" {
  description = "TCP ports task VMs may use to reach the proxy. The proxy itself is built in T6."
  type        = list(string)
  default     = ["3128"]
}

variable "image_build_subnet_cidr" {
  description = "Primary range of the image build subnet (builder VM and check-image.sh test VM). Must not overlap the ENG-3 task (10.20.0.0/22) and proxy (10.20.8.0/26) subnets."
  type        = string
  default     = "10.20.9.0/28"
}

variable "github_repository" {
  description = "GitHub repository (owner/name) whose Actions may authenticate through the harness Workload Identity pool."
  type        = string
  default     = "tristan-secord/grokbot-demo"
}

variable "anthropic_key_people" {
  description = "Developers, as slug => Google account (\"user:name@domain\"). Each gets a Secret Manager secret anthropic-key-<slug>: the proxy's service account can read it, and that developer can only add versions to it. Removing an entry deletes that secret and all its versions. Set in developers.auto.tfvars; see RUNBOOK.md."
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for p in keys(var.anthropic_key_people) : can(regex("^[a-z0-9]([a-z0-9-]{0,48}[a-z0-9])?$", p))])
    error_message = "Each slug must be 1-50 characters of lowercase letters, digits and hyphens, and start and end with a letter or digit."
  }

  validation {
    condition     = alltrue([for m in values(var.anthropic_key_people) : can(regex("^user:[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", m))])
    error_message = "Each value must be a Google account in IAM member form, \"user:name@domain\"."
  }
}
