terraform {
  required_version = ">= 1.11"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.46"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.9"
    }
  }

  # State em um bucket privado. O nome é passado no init:
  # terraform init -backend-config="bucket=SEU_PROJETO-tfstate"
  backend "gcs" {
    prefix = "restaurant-app"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}
