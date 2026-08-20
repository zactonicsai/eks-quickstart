# ---------------------------------------------------------------------------
# Things about YOUR existing AWS setup. Fill these in terraform.tfvars.
# ---------------------------------------------------------------------------

variable "region" {
  description = "AWS region your EKS cluster lives in"
  type        = string
  default     = "us-east-1"
}

variable "cluster_name" {
  description = "Name of the EXISTING EKS cluster"
  type        = string
}

variable "node_group_name" {
  description = "Name of the EXISTING managed node group the pods must run on"
  type        = string
}

variable "subnet_ids" {
  description = "EXISTING subnet IDs for the load balancer (use PUBLIC subnets for an internet-facing site)"
  type        = list(string)
}

variable "internet_facing" {
  description = "true = public website, false = internal-only load balancer"
  type        = bool
  default     = true
}

variable "use_lb_controller" {
  description = <<-EOT
    true  = your cluster has the AWS Load Balancer Controller installed (modern, recommended)
    false = use the old built-in in-tree AWS cloud provider annotations (works on plain clusters)
    Check with: kubectl get deployment -n kube-system aws-load-balancer-controller
  EOT
  type        = bool
  default     = false
}

# ---------------------------------------------------------------------------
# App settings
# ---------------------------------------------------------------------------

variable "namespace" {
  description = "Kubernetes namespace to create for the app"
  type        = string
  default     = "hello-world"
}

variable "app_name" {
  type    = string
  default = "hello-world-web"
}

variable "image" {
  description = "Full image URI, e.g. 1234567890.dkr.ecr.us-east-1.amazonaws.com/hello-world-web:v1 (leave empty to use the ECR repo created here)"
  type        = string
  default     = ""
}

variable "image_tag" {
  type    = string
  default = "v1"
}

variable "replicas" {
  description = "How many copies of the app to run"
  type        = number
  default     = 2
}

variable "create_ecr_repository" {
  description = "true = let Terraform create the ECR repo to store the image"
  type        = bool
  default     = true
}

variable "greeting" {
  type    = string
  default = "Hello World from Amazon EKS"
}
