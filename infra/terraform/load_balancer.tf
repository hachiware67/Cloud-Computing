# Global external Application Load Balancer: the only public entry point.

resource "google_compute_global_address" "lb" {
  name = "${var.name}-lb-ip"
}

locals {
  # nip.io resolves <a-b-c-d>.nip.io to a.b.c.d, giving the LB a hostname for a
  # managed TLS certificate without buying a domain.
  lb_hostname = "${replace(google_compute_global_address.lb.address, ".", "-")}.nip.io"
}

# Separate from the autohealing check: stricter, so a struggling VM leaves the
# rotation quickly while autohealing waits longer before recreating it.
resource "google_compute_health_check" "lb" {
  name                = "${var.name}-lb-health"
  check_interval_sec  = 5
  timeout_sec         = 3
  healthy_threshold   = 2
  unhealthy_threshold = 2

  http_health_check {
    port_specification = "USE_SERVING_PORT"
    request_path       = "/api/health"
  }

  log_config {
    enable = true # health-check state changes appear in Cloud Logging
  }
}

resource "google_compute_backend_service" "app" {
  name                            = "${var.name}-backend"
  load_balancing_scheme           = "EXTERNAL_MANAGED"
  protocol                        = "HTTP"
  port_name                       = "http"
  timeout_sec                     = 30
  connection_draining_timeout_sec = 30
  health_checks                   = [google_compute_health_check.lb.id]

  backend {
    group           = google_compute_region_instance_group_manager.app.instance_group
    balancing_mode  = "UTILIZATION"
    max_utilization = 0.8
    capacity_scaler = 1.0
  }

  log_config {
    enable      = true # every request: status, latency, backend VM
    sample_rate = 1.0
  }
}

resource "google_compute_url_map" "app" {
  name            = "${var.name}-url-map"
  default_service = google_compute_backend_service.app.id
}

resource "google_compute_target_http_proxy" "app" {
  name    = "${var.name}-http-proxy"
  url_map = google_compute_url_map.app.id
}

resource "google_compute_global_forwarding_rule" "http" {
  name                  = "${var.name}-http"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  ip_address            = google_compute_global_address.lb.id
  port_range            = "80"
  target                = google_compute_target_http_proxy.app.id
}

# ---------- Optional HTTPS ----------

resource "google_compute_managed_ssl_certificate" "app" {
  count = var.enable_https ? 1 : 0
  name  = "${var.name}-cert"

  managed {
    domains = [local.lb_hostname]
  }
}

resource "google_compute_target_https_proxy" "app" {
  count            = var.enable_https ? 1 : 0
  name             = "${var.name}-https-proxy"
  url_map          = google_compute_url_map.app.id
  ssl_certificates = [google_compute_managed_ssl_certificate.app[0].id]
}

resource "google_compute_global_forwarding_rule" "https" {
  count                 = var.enable_https ? 1 : 0
  name                  = "${var.name}-https"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  ip_address            = google_compute_global_address.lb.id
  port_range            = "443"
  target                = google_compute_target_https_proxy.app[0].id
}
