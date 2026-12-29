variable "project_id" {
  description = "ID do projeto na GCP."
  type        = string
}

variable "region" {
  description = "Região de todos os recursos."
  type        = string
  default     = "southamerica-east1"
}

variable "app_name" {
  description = "Nome do serviço; também é o prefixo dos demais recursos."
  type        = string
  default     = "restaurant-app"
}

variable "github_repository" {
  description = "Repositório autorizado a fazer deploy, no formato usuario/repositorio (igual ao GitHub, com maiúsculas e minúsculas)."
  type        = string

  validation {
    condition     = can(regex("^[^/ ]+/[^/ ]+$", var.github_repository))
    error_message = "Use o formato usuario/repositorio, sem https://."
  }
}

variable "alert_email" {
  description = "E-mail que recebe os alertas."
  type        = string
}

variable "otlp_endpoint" {
  description = "Endereço OTLP do Grafana Cloud."
  type        = string
}

variable "otlp_headers" {
  description = "Cabeçalho de autenticação do Grafana Cloud: Authorization=Basic%20TOKEN (com %20 no lugar do espaço)."
  type        = string
  sensitive   = true

  validation {
    condition     = startswith(var.otlp_headers, "Authorization=Basic%20")
    error_message = "O valor precisa começar com Authorization=Basic%20 (troque o espaço por %20)."
  }
}
