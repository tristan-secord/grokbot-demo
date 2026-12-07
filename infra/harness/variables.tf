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
