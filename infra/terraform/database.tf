# Cloud SQL for PostgreSQL with a private IP only (no public endpoint).
# Single-zone on purpose: database failover is outside the project's scope.

resource "random_password" "db" {
  length  = 32
  special = false
}

resource "google_sql_database_instance" "db" {
  name             = "${var.name}-db"
  region           = var.region
  database_version = "POSTGRES_16"
  # Allows `terraform destroy` for a course project; turn on for real data.
  deletion_protection = false

  depends_on = [google_service_networking_connection.private_services]

  settings {
    edition           = "ENTERPRISE"
    tier              = var.db_tier
    availability_type = "ZONAL"
    disk_type         = "PD_SSD"
    disk_size         = 10
    disk_autoresize   = true

    ip_configuration {
      ipv4_enabled                                  = false
      private_network                               = google_compute_network.vpc.id
      enable_private_path_for_google_cloud_services = true
      ssl_mode                                      = "ENCRYPTED_ONLY"
    }

    backup_configuration {
      enabled                        = true
      start_time                     = "19:00" # 02:00 in Vietnam
      point_in_time_recovery_enabled = false
    }

    insights_config {
      query_insights_enabled  = true
      record_application_tags = false
      record_client_address   = false
    }

    database_flags {
      name  = "log_min_duration_statement"
      value = "500" # log queries slower than 500 ms
    }
  }
}

resource "google_sql_database" "app" {
  name     = "diyshop"
  instance = google_sql_database_instance.db.name
}

resource "google_sql_user" "app" {
  name     = "diyshop"
  instance = google_sql_database_instance.db.name
  password = random_password.db.result
  # PostgreSQL refuses to drop a role that owns tables; the instance deletion removes it.
  deletion_policy = "ABANDON"
}
