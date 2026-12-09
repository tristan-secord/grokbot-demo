terraform {
  required_version = ">= 1.5.0"

  # Partial configuration: bucket and prefix come from `-backend-config=backend.hcl`.
  # Same state bucket as infra/harness and infra/orca-poc, distinct prefix. See README.md.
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

  # Applied to every resource that supports labels.
  default_labels = local.labels
}

locals {
  labels = {
    purpose = "scout"
  }
}
