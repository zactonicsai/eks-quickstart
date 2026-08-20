variable "docker_host" {
  description = "How Terraform reaches Docker. Windows: npipe:////./pipe/docker_engine"
  type        = string
  default     = "unix:///var/run/docker.sock"
}

variable "kubeconfig_path" {
  type    = string
  default = "~/.kube/config"
}

variable "kube_context" {
  description = "kubectl context for Docker Desktop's cluster (see: kubectl config get-contexts)"
  type        = string
  default     = "docker-desktop"
}

variable "image_name" {
  type    = string
  default = "hello-world-web:local"
}

variable "node_group_name" {
  description = "Pretend node group name. We LABEL local worker nodes with this, exactly like EKS does."
  type        = string
  default     = "local-node-group"
}

variable "replicas" {
  type    = number
  default = 2
}

variable "greeting" {
  type    = string
  default = "Hello World from Docker Desktop Kubernetes"
}

variable "kind_mode" {
  description = "true if Docker Desktop Kubernetes is running in kind (multi-node) mode - the image must then be loaded into the cluster"
  type        = bool
  default     = false
}

variable "kind_cluster_name" {
  description = "Docker Desktop's kind cluster is called 'desktop'"
  type        = string
  default     = "desktop"
}

variable "node_names" {
  description = <<-EOT
    Normally leave this empty and Terraform discovers the nodes itself.
    Set it (e.g. ["desktop-worker", "desktop-worker2"]) if the discovery step
    cannot reach the cluster at plan time and you want to skip it.
    Get the names with: kubectl get nodes
  EOT
  type        = list(string)
  default     = []
}

variable "service_type" {
  description = <<-EOT
    LoadBalancer works on Docker Desktop's own Kubernetes (it publishes on localhost).
    Use NodePort on a plain kind cluster, where nothing hands out load balancers
    unless you install cloud-provider-kind.
  EOT
  type        = string
  default     = "LoadBalancer"
}

variable "node_port" {
  description = "Fixed NodePort used when service_type = NodePort. The create-local-cluster.sh script maps this to localhost:8080."
  type        = number
  default     = 30080
}
