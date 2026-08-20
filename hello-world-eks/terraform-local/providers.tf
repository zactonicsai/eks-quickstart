terraform {
  required_version = ">= 1.5.0"

  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 4.5"
    }

    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.2"
    }
  }
}

# Docker Desktop
provider "docker" {
  host = var.docker_host
}

# Local kind Kubernetes cluster
provider "kubernetes" {
  config_path    = pathexpand("~/.kube/config")
  config_context = "kind-desktop-lab"
}