resource "google_monitoring_notification_channel" "email" {
  display_name = "E-mail de alertas"
  type         = "email"

  labels = {
    email_address = var.alert_email
  }

  depends_on = [google_project_service.apis]
}

# Acessa a URL a cada minuto, de várias regiões do mundo, como um usuário faria.
resource "google_monitoring_uptime_check_config" "home" {
  display_name = "${var.app_name}: página inicial"
  period       = "60s"
  timeout      = "10s"

  http_check {
    path         = "/"
    port         = 443
    use_ssl      = true
    validate_ssl = true
  }

  monitored_resource {
    type = "uptime_url"
    labels = {
      project_id = var.project_id
      host       = trimprefix(google_cloud_run_v2_service.app.uri, "https://")
    }
  }
}

# Alerta 1 - sintoma: o site está fora do ar
resource "google_monitoring_alert_policy" "uptime" {
  display_name          = "${var.app_name}: aplicação fora do ar"
  combiner              = "OR"
  severity              = "CRITICAL"
  notification_channels = [google_monitoring_notification_channel.email.id]

  conditions {
    display_name = "Uptime check falhando em mais de uma região por 2 minutos"

    condition_threshold {
      filter          = "resource.type = \"uptime_url\" AND metric.type = \"monitoring.googleapis.com/uptime_check/check_passed\" AND metric.labels.check_id = \"${google_monitoring_uptime_check_config.home.uptime_check_id}\""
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

  documentation {
    mime_type = "text/markdown"
    content   = <<-EOT
      **A aplicação não responde.** O que verificar, nesta ordem:
      1. Abra ${google_cloud_run_v2_service.app.uri} no navegador.
      2. Cloud Run > ${var.app_name} > Revisões: houve deploy recente? Se sim, volte o tráfego para a revisão anterior.
      3. Cloud Run > ${var.app_name} > Registros: procure erros de inicialização ou de conexão com o banco.
      4. SQL > ${google_sql_database_instance.db.name}: a instância está em execução?
    EOT
  }
}

# Alerta 2 - sintoma: o site responde, mas com erro
resource "google_monitoring_alert_policy" "errors_5xx" {
  display_name          = "${var.app_name}: erros 5xx acima do normal"
  combiner              = "OR"
  severity              = "ERROR"
  notification_channels = [google_monitoring_notification_channel.email.id]

  conditions {
    display_name = "Mais de 10 respostas 5xx em 5 minutos"

    condition_threshold {
      filter          = "resource.type = \"cloud_run_revision\" AND resource.labels.service_name = \"${var.app_name}\" AND metric.type = \"run.googleapis.com/request_count\" AND metric.labels.response_code_class = \"5xx\""
      comparison      = "COMPARISON_GT"
      threshold_value = 10
      duration        = "0s"

      aggregations {
        alignment_period     = "300s"
        per_series_aligner   = "ALIGN_DELTA"
        cross_series_reducer = "REDUCE_SUM"
      }
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = <<-EOT
      **A aplicação está no ar, mas falhando.** O que verificar:
      1. Logs Explorer: `resource.type="cloud_run_revision" AND resource.labels.service_name="${var.app_name}" AND httpRequest.status>=500`
      2. É uma rota só ou são todas? Todas costuma ser o banco; uma só costuma ser o código.
      3. Começou depois de um deploy? Volte o tráfego para a revisão anterior.
      4. Grafana: veja os traces com erro para achar onde a requisição falhou.
    EOT
  }
}

# Alerta 3 - causa: o banco é o gargalo conhecido da arquitetura
resource "google_monitoring_alert_policy" "db_cpu" {
  display_name          = "${var.app_name}: CPU do banco alta"
  combiner              = "OR"
  severity              = "WARNING"
  notification_channels = [google_monitoring_notification_channel.email.id]

  conditions {
    display_name = "CPU acima de 80% por 5 minutos"

    condition_threshold {
      filter          = "resource.type = \"cloudsql_database\" AND resource.labels.database_id = \"${var.project_id}:${google_sql_database_instance.db.name}\" AND metric.type = \"cloudsql.googleapis.com/database/cpu/utilization\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0.8
      duration        = "300s"

      aggregations {
        alignment_period   = "60s"
        per_series_aligner = "ALIGN_MEAN"
      }
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = <<-EOT
      **O banco está sobrecarregado.** O que verificar:
      1. SQL > ${google_sql_database_instance.db.name} > Query Insights ou Registros: há consultas lentas?
      2. Grafana: o tráfego aumentou junto?
      3. Se for carga legítima, aumente o `tier` em database.tf (a troca reinicia o banco).
    EOT
  }
}
