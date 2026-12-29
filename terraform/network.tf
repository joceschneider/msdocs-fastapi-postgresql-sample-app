# Rede privada por onde a aplicação alcança o banco.
resource "google_compute_network" "vpc" {
  name                    = "${var.app_name}-vpc"
  auto_create_subnetworks = false

  depends_on = [google_project_service.apis]
}

# Sub-rede de onde o Cloud Run sai (Direct VPC egress).
resource "google_compute_subnetwork" "app" {
  name                     = "${var.app_name}-subnet"
  network                  = google_compute_network.vpc.id
  region                   = var.region
  ip_cidr_range            = "10.10.0.0/24"
  private_ip_google_access = true

  log_config {
    aggregation_interval = "INTERVAL_10_MIN"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# O Cloud SQL vive em uma rede do Google. Reservamos uma faixa de IPs nossa para ele
# e ligamos as duas redes (private services access).
resource "google_compute_global_address" "sql_range" {
  name          = "${var.app_name}-sql-range"
  network       = google_compute_network.vpc.id
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = 16
}

resource "google_service_networking_connection" "sql" {
  network                 = google_compute_network.vpc.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.sql_range.name]
}
