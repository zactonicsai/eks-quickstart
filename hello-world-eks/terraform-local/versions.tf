terraform {
  required_version = ">= 1.5.0"

  required_providers {
    # Builds the image on your laptop (same job as "docker build").
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.0"
    }
    # Talks to the Kubernetes that ships inside Docker Desktop.
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.30"
    }
  }
}
