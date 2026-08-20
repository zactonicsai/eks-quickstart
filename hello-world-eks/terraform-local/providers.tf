provider "docker" {
  # Mac/Linux: unix socket. Windows: npipe:////./pipe/docker_engine
  host = var.docker_host
}

provider "kubernetes" {
  # Your normal kubeconfig file, pointed at Docker Desktop's cluster.
  # Find the right context name with:  kubectl config get-contexts
  #   kubeadm (single-node) mode -> "docker-desktop"
  #   kind (multi-node) mode     -> usually "desktop" or "kind-desktop"
  config_path    = var.kubeconfig_path
  config_context = var.kube_context
}
