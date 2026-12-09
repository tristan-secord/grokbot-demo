variable "project_id" {
  description = "GCP project that hosts the Scout VM."
  type        = string
  default     = "spaces-poc-513618"
}

variable "region" {
  description = "GCP region for Scout."
  type        = string
  default     = "us-central1"
}
