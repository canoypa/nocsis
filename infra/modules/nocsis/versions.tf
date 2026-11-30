terraform {
  required_version = ">= 1.10"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.11"
    }
    google-beta = {
      source  = "hashicorp/google-beta"
      version = "~> 8.11"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.14"
    }
  }
}
