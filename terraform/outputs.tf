output "app_url" {
  description = "URL pública da aplicação."
  value       = google_cloud_run_v2_service.app.uri
}

output "github_workload_identity_provider" {
  description = "Valor da variável WIF_PROVIDER no GitHub."
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "github_deployer_service_account" {
  description = "Valor da variável DEPLOYER_SA no GitHub."
  value       = google_service_account.deployer.email
}
