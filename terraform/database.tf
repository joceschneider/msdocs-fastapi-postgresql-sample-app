# Senha gerada: ninguém precisa ver nem digitar.
# special = false porque a aplicação monta a URL de conexão sem tratar caracteres como @ e /.
resource "random_password" "db" {
  length  = 32
  special = false
}

resource "google_sql_database_instance" "db" {
  name             = "${var.app_name}-db"
  database_version = "POSTGRES_16"
  region           = var.region

  # Permite o "terraform destroy" depois da apresentação. Em produção seria true.
  deletion_protection = false

  settings {
    edition           = "ENTERPRISE"
    tier              = "db-f1-micro"
    availability_type = "ZONAL" # em produção: REGIONAL (réplica em outra zona, com failover)
    disk_type         = "PD_SSD"
    disk_size         = 10

    ip_configuration {
      ipv4_enabled    = false                         # SEM IP público
      private_network = google_compute_network.vpc.id # só IP privado, dentro da VPC
      ssl_mode        = "ENCRYPTED_ONLY"              # só aceita conexão criptografada (TLS)
    }

    backup_configuration {
      enabled                        = true
      start_time                     = "06:00" # UTC = 03:00 em Brasília
      point_in_time_recovery_enabled = true
      transaction_log_retention_days = 7

      backup_retention_settings {
        retained_backups = 7
      }
    }

    # Logs do Postgres úteis para investigar problemas
    database_flags {
      name  = "log_checkpoints"
      value = "on"
    }
    database_flags {
      name  = "log_connections"
      value = "on"
    }
    database_flags {
      name  = "log_disconnections"
      value = "on"
    }
    database_flags {
      name  = "log_lock_waits"
      value = "on"
    }
    database_flags {
      name  = "log_temp_files"
      value = "0"
    }
  }

  # A conexão privada precisa existir antes. O Terraform não descobre isso sozinho,
  # porque nenhum atributo dela é usado aqui.
  depends_on = [google_service_networking_connection.sql]
}

resource "google_sql_database" "app" {
  name     = "restaurants"
  instance = google_sql_database_instance.db.name

  # No destroy, remove o usuário e o banco junto com a instância (evita erro de dependência)
  deletion_policy = "ABANDON"
}

resource "google_sql_user" "app" {
  name            = "app_user"
  instance        = google_sql_database_instance.db.name
  password        = random_password.db.result
  deletion_policy = "ABANDON"
}
