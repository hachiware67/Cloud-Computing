# One custom VPC. Application VMs get no external IP: the load balancer reaches
# them over Google's network, and they reach the Internet (package installs)
# only outbound through Cloud NAT. Cloud SQL lives in Google's service network,
# peered into this VPC, with a private IP only.

resource "google_compute_network" "vpc" {
  name                    = "${var.name}-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "app" {
  name                     = "${var.name}-app-subnet"
  region                   = var.region
  network                  = google_compute_network.vpc.id
  ip_cidr_range            = "10.10.0.0/24"
  private_ip_google_access = true # reach Google APIs (Logging, Secret Manager, Storage) without public IPs

  log_config {
    aggregation_interval = "INTERVAL_30_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# Proxy-only subnet is not needed: the global external Application Load Balancer
# runs on Google Front Ends, not inside this VPC.

resource "google_compute_router" "router" {
  name    = "${var.name}-router"
  region  = var.region
  network = google_compute_network.vpc.id
}

resource "google_compute_router_nat" "nat" {
  name                               = "${var.name}-nat"
  router                             = google_compute_router.router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# ---------- Private Service Access for Cloud SQL ----------

resource "google_compute_global_address" "private_services" {
  name          = "${var.name}-private-services"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = 20
  network       = google_compute_network.vpc.id
}

resource "google_service_networking_connection" "private_services" {
  network                 = google_compute_network.vpc.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.private_services.name]
  # Cloud SQL releases the peering a while after the instance is deleted; abandoning
  # it lets `terraform destroy` finish, and the VPC deletion removes it anyway.
  deletion_policy = "ABANDON"
}

# ---------- Firewall: only the tiers that need to talk can talk ----------
# VPC ingress is denied by default; these are the only openings.

resource "google_compute_firewall" "lb_to_app" {
  name        = "${var.name}-allow-lb-to-app"
  network     = google_compute_network.vpc.id
  description = "Load balancer and health checks reach the app port only."
  direction   = "INGRESS"
  # Google Front End / health-check source ranges.
  source_ranges = ["35.191.0.0/16", "130.211.0.0/22"]
  target_tags   = ["${var.name}-app"]

  allow {
    protocol = "tcp"
    ports    = ["8081"]
  }
}

resource "google_compute_firewall" "iap_ssh" {
  name          = "${var.name}-allow-iap-ssh"
  network       = google_compute_network.vpc.id
  description   = "Operator SSH only through Identity-Aware Proxy; VMs have no public IP."
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["${var.name}-app"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}
