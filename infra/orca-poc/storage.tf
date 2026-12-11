# ENG-53: one bucket per human user for bot status updates and docs,
# named <users_name>-bot-status-updates.
# Users come from var.developers (developers.auto.tfvars).
# Each user writes only to their own bucket. A reader-only service account,
# reserved for the later Chief of staff bot, can read every user bucket.
# Path layout inside each bucket: docs/eng-53.md.

resource "google_storage_bucket" "bot_status_updates" {
  for_each = var.developers

  name                        = "${each.key}-bot-status-updates"
  project                     = var.project_id
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  versioning {
    enabled = true
  }

  lifecycle_rule {
    condition {
      days_since_noncurrent_time = 30
    }
    action {
      type = "Delete"
    }
  }

  labels = {
    user = each.key
  }

  depends_on = [google_project_service.this]
}

# The user creates, overwrites, deletes and lists objects in their own bucket only.
resource "google_storage_bucket_iam_member" "bot_status_updates_owner" {
  for_each = var.developers

  bucket = google_storage_bucket.bot_status_updates[each.key].name
  role   = "roles/storage.objectAdmin"
  member = each.value.google_account
}

# Reserved for the Chief of staff bot. No key is created; whatever runs the
# bot later impersonates this account or attaches it to its VM.
resource "google_service_account" "chief_of_staff_reader" {
  project      = var.project_id
  account_id   = "chief-of-staff-reader"
  display_name = "Chief of staff bot (reader)"
  description  = "ENG-53: objectViewer on every bot status updates bucket, nothing else."

  depends_on = [google_project_service.this]
}

resource "google_storage_bucket_iam_member" "bot_status_updates_chief_of_staff_reader" {
  for_each = var.developers

  bucket = google_storage_bucket.bot_status_updates[each.key].name
  role   = "roles/storage.objectViewer"
  member = google_service_account.chief_of_staff_reader.member
}
