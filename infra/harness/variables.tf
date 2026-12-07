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
  description = "Developer slugs. Each gets a Secret Manager secret anthropic-key-<slug> that only the proxy's service account can read. Removing a slug deletes that secret and all its versions. See RUNBOOK.md."
  type        = set(string)
  default     = []

  validation {
    condition     = alltrue([for p in var.anthropic_key_people : can(regex("^[a-z0-9]([a-z0-9-]{0,48}[a-z0-9])?$", p))])
    error_message = "Each slug must be 1-50 characters of lowercase letters, digits and hyphens, and start and end with a letter or digit."
  }
}
