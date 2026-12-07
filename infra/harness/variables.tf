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
