# Inputs for the shared "hello app" module.
# The SAME module is used by terraform-local (Docker Desktop Kubernetes)
# and terraform-eks (Amazon EKS). Only the values change.

variable "namespace" {
  type    = string
  default = "hello-world2"
}

variable "app_name" {
  type    = string
  default = "hello-world-web"
}

variable "image" {
  description = "Full image reference, e.g. hello-world-web:local or 123.dkr.ecr...:v1"
  type        = string
}

variable "image_pull_policy" {
  description = "IfNotPresent = use the local copy if the node already has it. Never = never download."
  type        = string
  default     = "IfNotPresent"
}

variable "replicas" {
  type    = number
  default = 2
}

variable "greeting" {
  type    = string
  default = "Hello World"
}

# --- node group targeting -------------------------------------------------
variable "node_group_label_key" {
  description = "Label key that identifies a node group. EKS sets this automatically."
  type        = string
  default     = "eks.amazonaws.com/nodegroup"
}

variable "node_group_name" {
  description = "Value of the label above. Pods will ONLY run on nodes wearing it."
  type        = string
}

# --- networking -----------------------------------------------------------
variable "service_type" {
  type    = string
  default = "LoadBalancer"
}

variable "node_port" {
  description = "Fixed NodePort (30000-32767). Only used when service_type = NodePort. null = let Kubernetes pick."
  type        = number
  default     = null
}

variable "service_annotations" {
  type    = map(string)
  default = {}
}

variable "wait_for_load_balancer" {
  type    = bool
  default = true
}

variable "enable_zone_spread" {
  description = "Spread pods across AZs. Useful on EKS, pointless on a laptop."
  type        = bool
  default     = true
}

variable "create_namespace" {
  type    = bool
  default = true
}
