# ---------- Buckets ----------

# Product images: public catalogue content, readable by anyone, writable only
# by the application's service account.
resource "google_storage_bucket" "images" {
  name                        = "${var.project_id}-${var.name}-images"
  location                    = var.region
  uniform_bucket_level_access = true
  force_destroy               = true
}

resource "google_storage_bucket_iam_member" "images_public_read" {
  bucket = google_storage_bucket.images.name
  role   = "roles/storage.objectViewer"
  member = "allUsers"
}

resource "google_storage_bucket_iam_member" "images_app_write" {
  bucket = google_storage_bucket.images.name
  role   = "roles/storage.objectAdmin"
  member = google_service_account.app.member
}

# Release artifacts: private. Every build is uploaded under a content-hash name,
# so a new jar produces a new instance template and a rolling update.
resource "google_storage_bucket" "artifacts" {
  name                        = "${var.project_id}-${var.name}-artifacts"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true

  versioning {
    enabled = true
  }
}

resource "google_storage_bucket_object" "app_jar" {
  name   = "releases/diy-shop-${filemd5(var.artifact_path)}.jar"
  bucket = google_storage_bucket.artifacts.name
  source = var.artifact_path
}

resource "google_storage_bucket_iam_member" "artifacts_app_read" {
  bucket = google_storage_bucket.artifacts.name
  role   = "roles/storage.objectViewer"
  member = google_service_account.app.member
}

# ---------- Secrets ----------
# Only the application's service account can read them; VMs fetch them at boot.

locals {
  secrets = {
    db-password          = random_password.db.result
    seller-password-hash = var.seller_password_hash
  }
}

resource "google_secret_manager_secret" "app" {
  for_each  = local.secrets
  secret_id = "${var.name}-${each.key}"

  replication {
    user_managed {
      replicas {
        location = var.region
      }
    }
  }
}

resource "google_secret_manager_secret_version" "app" {
  for_each    = local.secrets
  secret      = google_secret_manager_secret.app[each.key].id
  secret_data = each.value
}

resource "google_secret_manager_secret_iam_member" "app" {
  for_each  = local.secrets
  secret_id = google_secret_manager_secret.app[each.key].id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.app.member
}
