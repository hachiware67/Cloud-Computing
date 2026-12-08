# Observability: request/latency/error metrics come from the load balancer,
# VM metrics and app logs from the Ops Agent, database metrics from Cloud SQL.

resource "google_monitoring_notification_channel" "email" {
  count        = var.alert_email == "" ? 0 : 1
  display_name = "${var.name} alerts"
  type         = "email"
  labels = {
    email_address = var.alert_email
  }
}

locals {
  notification_channels = google_monitoring_notification_channel.email[*].id
  # Built from names known before apply (the resources use the same names), so
  # the dashboard JSON is fully known at plan time and passes validation.
  lb_filter = "resource.type = \"https_lb_rule\" AND resource.labels.url_map_name = \"${var.name}-url-map\""
}

# Application errors counted from the structured app log.
resource "google_logging_metric" "app_errors" {
  name   = "${var.name}/app_errors"
  filter = "resource.type=\"gce_instance\" AND log_id(\"diyshop-app\") AND severity>=ERROR"

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
  }
}

resource "google_monitoring_uptime_check_config" "health" {
  display_name = "${var.name} /api/health"
  timeout      = "10s"
  period       = "60s"

  http_check {
    path = "/api/health"
    port = 80
  }

  monitored_resource {
    type = "uptime_url"
    labels = {
      project_id = var.project_id
      host       = google_compute_global_address.lb.address
    }
  }
}

resource "google_monitoring_alert_policy" "uptime" {
  display_name          = "${var.name}: site unreachable"
  combiner              = "OR"
  notification_channels = local.notification_channels

  conditions {
    display_name = "Uptime check failing"
    condition_threshold {
      filter          = "metric.type=\"monitoring.googleapis.com/uptime_check/check_passed\" AND resource.type=\"uptime_url\" AND metric.label.check_id=\"${google_monitoring_uptime_check_config.health.uptime_check_id}\""
      comparison      = "COMPARISON_GT"
      threshold_value = 1
      duration        = "120s"
      aggregations {
        alignment_period     = "60s"
        per_series_aligner   = "ALIGN_NEXT_OLDER"
        cross_series_reducer = "REDUCE_COUNT_FALSE"
        group_by_fields      = ["resource.label.host"]
      }
    }
  }
}

resource "google_monitoring_alert_policy" "lb_5xx" {
  display_name          = "${var.name}: 5xx responses"
  combiner              = "OR"
  notification_channels = local.notification_channels

  conditions {
    display_name = "More than 5 server errors per minute"
    condition_threshold {
      filter          = "metric.type=\"loadbalancing.googleapis.com/https/request_count\" AND ${local.lb_filter} AND metric.label.response_code_class=500"
      comparison      = "COMPARISON_GT"
      threshold_value = 5
      duration        = "60s"
      aggregations {
        alignment_period     = "60s"
        per_series_aligner   = "ALIGN_DELTA"
        cross_series_reducer = "REDUCE_SUM"
      }
    }
  }
}

resource "google_monitoring_alert_policy" "lb_latency" {
  display_name          = "${var.name}: slow responses"
  combiner              = "OR"
  notification_channels = local.notification_channels

  conditions {
    display_name = "95th percentile latency above 1 s"
    condition_threshold {
      filter          = "metric.type=\"loadbalancing.googleapis.com/https/total_latencies\" AND ${local.lb_filter}"
      comparison      = "COMPARISON_GT"
      threshold_value = 1000
      duration        = "180s"
      aggregations {
        alignment_period     = "60s"
        per_series_aligner   = "ALIGN_PERCENTILE_95"
        cross_series_reducer = "REDUCE_MAX"
      }
    }
  }
}

resource "google_monitoring_alert_policy" "app_errors" {
  display_name          = "${var.name}: application errors"
  combiner              = "OR"
  notification_channels = local.notification_channels

  conditions {
    display_name = "ERROR log entries"
    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.app_errors.name}\" AND resource.type=\"gce_instance\""
      comparison      = "COMPARISON_GT"
      threshold_value = 5
      duration        = "0s"
      aggregations {
        alignment_period     = "300s"
        per_series_aligner   = "ALIGN_DELTA"
        cross_series_reducer = "REDUCE_SUM"
      }
    }
  }
}

resource "google_monitoring_alert_policy" "db_cpu" {
  display_name          = "${var.name}: database CPU high"
  combiner              = "OR"
  notification_channels = local.notification_channels

  conditions {
    display_name = "Cloud SQL CPU above 80%"
    condition_threshold {
      filter          = "metric.type=\"cloudsql.googleapis.com/database/cpu/utilization\" AND resource.type=\"cloudsql_database\" AND resource.label.database_id=\"${var.project_id}:${google_sql_database_instance.db.name}\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0.8
      duration        = "300s"
      aggregations {
        alignment_period   = "60s"
        per_series_aligner = "ALIGN_MEAN"
      }
    }
  }
}

resource "google_monitoring_dashboard" "app" {
  dashboard_json = templatefile("${path.module}/templates/dashboard.json", {
    name = var.name
    # The template places values inside JSON strings, so pass them JSON-escaped.
    lb_filter    = replace(jsonencode(local.lb_filter), "/^\"|\"$/", "")
    mig_name     = "${var.name}-app-mig"
    db_id        = "${var.project_id}:${var.name}-db"
    error_metric = "${var.name}/app_errors"
  })

  depends_on = [
    google_compute_backend_service.app,
    google_compute_region_instance_group_manager.app,
    google_sql_database_instance.db,
    google_logging_metric.app_errors,
  ]
}
