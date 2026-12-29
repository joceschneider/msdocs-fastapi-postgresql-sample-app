# ---------- Imagens Docker ----------
resource "google_artifact_registry_repository" "app" {
  repository_id = var.app_name
  location      = var.region
  format        = "DOCKER"
  description   = "Imagens da aplicação"

  depends_on = [google_project_service.apis]
}

# ---------- Identidade da aplicação ----------
# Conta própria, que só pode ler os dois segredos abaixo (menor privilégio).
resource "google_service_account" "app" {
  account_id   = "${var.app_name}-run"
  display_name = "Aplicação no Cloud Run"

  depends_on = [google_project_service.apis]
}

# ---------- Segredos ----------
resource "google_secret_manager_secret" "db_password" {
  secret_id = "${var.app_name}-db-password"

  replication {
    auto {}
  }

  depends_on = [google_project_service.apis]
}

resource "google_secret_manager_secret_version" "db_password" {
  secret      = google_secret_manager_secret.db_password.id
  secret_data = random_password.db.result
}

resource "google_secret_manager_secret" "otlp_headers" {
  secret_id = "${var.app_name}-otlp-headers"

  replication {
    auto {}
  }

  depends_on = [google_project_service.apis]
}

resource "google_secret_manager_secret_version" "otlp_headers" {
  secret      = google_secret_manager_secret.otlp_headers.id
  secret_data = var.otlp_headers
}

resource "google_secret_manager_secret_iam_member" "db_password" {
  secret_id = google_secret_manager_secret.db_password.id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.app.member
}

resource "google_secret_manager_secret_iam_member" "otlp_headers" {
  secret_id = google_secret_manager_secret.otlp_headers.id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.app.member
}

# ---------- Cloud Run ----------
resource "google_cloud_run_v2_service" "app" {
  name                = var.app_name
  location            = var.region
  ingress             = "INGRESS_TRAFFIC_ALL"
  deletion_protection = false

  template {
    service_account                  = google_service_account.app.email
    max_instance_request_concurrency = 40
    timeout                          = "60s"

    scaling {
      min_instance_count = 0
      max_instance_count = 2 # teto de gasto e de conexões no banco
    }

    # Direct VPC egress: só o tráfego para IPs privados (o banco) sai pela VPC
    vpc_access {
      egress = "PRIVATE_RANGES_ONLY"

      network_interfaces {
        network    = google_compute_network.vpc.id
        subnetwork = google_compute_subnetwork.app.id
      }
    }

    containers {
      # Imagem de exemplo só para a primeira criação. Depois, quem troca a imagem é o pipeline.
      image = "us-docker.pkg.dev/cloudrun/container/hello"

      ports {
        container_port = 8000
      }

      resources {
        limits = {
          cpu    = "1"
          memory = "512Mi"
        }
        # false = CPU sempre disponível: o OpenTelemetry envia dados fora das requisições.
        # true sai bem mais barato, mas métricas e traces podem atrasar ou se perder.
        cpu_idle          = false
        startup_cpu_boost = true
      }

      env {
        name  = "DBHOST"
        value = google_sql_database_instance.db.private_ip_address
      }
      env {
        name  = "DBPORT"
        value = "5432"
      }
      env {
        name  = "DBNAME"
        value = google_sql_database.app.name
      }
      env {
        name  = "DBUSER"
        value = google_sql_user.app.name
      }
      env {
        name = "DBPASS"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.db_password.secret_id
            version = google_secret_manager_secret_version.db_password.version
          }
        }
      }
      env {
        name  = "PGSSLMODE" # lida pelo libpq: a aplicação se recusa a conectar sem TLS
        value = "require"
      }
      env {
        name  = "OTEL_SERVICE_NAME"
        value = var.app_name
      }
      env {
        name  = "OTEL_EXPORTER_OTLP_ENDPOINT"
        value = var.otlp_endpoint
      }
      env {
        name = "OTEL_EXPORTER_OTLP_HEADERS"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.otlp_headers.secret_id
            version = google_secret_manager_secret_version.otlp_headers.version
          }
        }
      }

      # A revisão nova só recebe tráfego quando a página inicial (que consulta o banco) responde
      startup_probe {
        period_seconds    = 10
        timeout_seconds   = 5
        failure_threshold = 12

        http_get {
          path = "/"
        }
      }

      # Reinicia o container se ele travar. Usa uma página que NÃO consulta o banco:
      # se o banco cair, reiniciar a aplicação não ajudaria.
      liveness_probe {
        period_seconds    = 30
        timeout_seconds   = 5
        failure_threshold = 3

        http_get {
          path = "/create"
        }
      }
    }
  }

  # Divisão de responsabilidades: o Terraform cuida da configuração do serviço e
  # o pipeline cuida de qual imagem está no ar.
  lifecycle {
    ignore_changes = [
      template[0].containers[0].image,
      client,
      client_version,
    ]
  }

  depends_on = [
    google_secret_manager_secret_iam_member.db_password,
    google_secret_manager_secret_iam_member.otlp_headers,
  ]
}

# O site é público: qualquer pessoa pode acessar a URL.
resource "google_cloud_run_v2_service_iam_member" "public" {
  name     = google_cloud_run_v2_service.app.name
  location = google_cloud_run_v2_service.app.location
  role     = "roles/run.invoker"
  member   = "allUsers"
}
