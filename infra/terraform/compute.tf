# Application tier: a regional Managed Instance Group spread over two zones,
# with autoscaling on CPU and autohealing on an HTTP health check.

# Baked image (scripts/gcp/build-image.sh: Debian 12 + Java + Ops Agent) when
# available, so a new VM only fetches the jar; plain Debian 12 otherwise, and the
# startup script installs the packages itself.
data "google_compute_image" "app" {
  family  = var.use_baked_image ? "${var.name}-base" : "debian-12"
  project = var.use_baked_image ? var.project_id : "debian-cloud"
}

# Least-privilege identity for the VMs: logs, metrics, its own secrets and buckets.
resource "google_service_account" "app" {
  account_id   = "${var.name}-app"
  display_name = "DIY Shop application VMs"
}

resource "google_project_iam_member" "app" {
  for_each = toset([
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
  ])
  project = var.project_id
  role    = each.value
  member  = google_service_account.app.member
}

resource "google_compute_instance_template" "app" {
  name_prefix  = "${var.name}-app-"
  machine_type = var.machine_type
  tags         = ["${var.name}-app"]

  disk {
    source_image = data.google_compute_image.app.self_link
    disk_type    = "pd-balanced"
    disk_size_gb = 10
    auto_delete  = true
    boot         = true
  }

  # No access_config block: the VM gets no external IP.
  network_interface {
    subnetwork = google_compute_subnetwork.app.id
  }

  service_account {
    email  = google_service_account.app.email
    scopes = ["cloud-platform"] # access is governed by the IAM roles above
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  metadata = {
    startup-script              = file("${path.module}/templates/startup.sh")
    enable-oslogin              = "TRUE"
    artifact-bucket             = google_storage_bucket.artifacts.name
    artifact-object             = google_storage_bucket_object.app_jar.name
    images-bucket               = google_storage_bucket.images.name
    db-host                     = google_sql_database_instance.db.private_ip_address
    db-name                     = google_sql_database.app.name
    db-user                     = google_sql_user.app.name
    db-password-secret          = google_secret_manager_secret.app["db-password"].secret_id
    seller-username             = var.seller_username
    seller-password-hash-secret = google_secret_manager_secret.app["seller-password-hash"].secret_id
    bank-name                   = var.bank_transfer.bank_name
    bank-code                   = var.bank_transfer.bank_code
    bank-bin                    = var.bank_transfer.bank_bin
    bank-account-number         = var.bank_transfer.account_number
    bank-account-name           = var.bank_transfer.account_name
  }

  lifecycle {
    create_before_destroy = true
  }

  # VMs read secrets and the jar at boot, so those permissions must exist first.
  depends_on = [
    google_secret_manager_secret_iam_member.app,
    google_secret_manager_secret_version.app,
    google_storage_bucket_iam_member.artifacts_app_read,
  ]
}

# Autohealing: recreate a VM whose app stops answering. More lenient than the
# load balancer check so a brief hiccup only takes the VM out of rotation.
resource "google_compute_health_check" "autohealing" {
  name                = "${var.name}-autohealing"
  check_interval_sec  = 10
  timeout_sec         = 5
  healthy_threshold   = 2
  unhealthy_threshold = 3

  http_health_check {
    port         = 8081
    request_path = "/api/health"
  }
}

resource "google_compute_region_instance_group_manager" "app" {
  name                      = "${var.name}-app-mig"
  region                    = var.region
  base_instance_name        = "${var.name}-app"
  distribution_policy_zones = var.zones

  version {
    instance_template = google_compute_instance_template.app.id
  }

  named_port {
    name = "http"
    port = 8081
  }

  auto_healing_policies {
    health_check      = google_compute_health_check.autohealing.id
    initial_delay_sec = 300 # first boot installs Java and the Ops Agent
  }

  # A new template (new jar or config) rolls out with zero capacity loss:
  # new VMs start first, old ones leave only after the new ones are up.
  update_policy {
    type                  = "PROACTIVE"
    minimal_action        = "REPLACE"
    max_surge_fixed       = length(var.zones)
    max_unavailable_fixed = 0
  }
}

resource "google_compute_region_autoscaler" "app" {
  name   = "${var.name}-app-autoscaler"
  region = var.region
  target = google_compute_region_instance_group_manager.app.id

  autoscaling_policy {
    min_replicas = var.min_replicas
    max_replicas = var.max_replicas
    # Seconds the autoscaler ignores a new VM's CPU. Booting (package install,
    # JVM start) burns >100% CPU; a shorter window made the autoscaler read that
    # as load and scale to the maximum with no traffic.
    cooldown_period = 360

    cpu_utilization {
      target = var.cpu_target
    }

    scale_in_control {
      time_window_sec = 300
      max_scaled_in_replicas {
        fixed = 1
      }
    }
  }
}
