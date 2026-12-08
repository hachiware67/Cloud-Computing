output "url" {
  description = "Storefront over HTTP (works as soon as the VMs are healthy)."
  value       = "http://${google_compute_global_address.lb.address}"
}

output "https_url" {
  description = "Storefront over HTTPS, once the managed certificate is ACTIVE."
  value       = var.enable_https ? "https://${local.lb_hostname}" : null
}

output "lb_ip" {
  value = google_compute_global_address.lb.address
}

output "instance_group" {
  value = google_compute_region_instance_group_manager.app.name
}

output "db_instance" {
  value = google_sql_database_instance.db.name
}

output "dashboard_url" {
  value = "https://console.cloud.google.com/monitoring/dashboards/builder/${element(split("/", google_monitoring_dashboard.app.id), 3)}?project=${var.project_id}"
}
