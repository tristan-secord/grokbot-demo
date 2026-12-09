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
