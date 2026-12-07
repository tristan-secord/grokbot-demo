terraform {
  required_version = ">= 1.5.0"

  # Partial configuration: bucket and prefix come from `-backend-config=backend.hcl`.
  # See README.md for the one-time bootstrap of the state bucket.
  backend "gcs" {}

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}
