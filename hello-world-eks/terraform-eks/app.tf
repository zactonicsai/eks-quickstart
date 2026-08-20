# ---------------------------------------------------------------------------
# Load balancer annotations: two different worlds, picked by var.use_lb_controller
#
# A) AWS Load Balancer Controller installed (modern, recommended):
#    builds a Network Load Balancer that sends traffic straight to pod IPs.
# B) No controller (plain cluster): the old in-tree AWS cloud provider builds
#    the load balancer. Fewer features, deprecated, but needs nothing extra.
# ---------------------------------------------------------------------------
locals {
  lb_annotations_controller = {
    "service.beta.kubernetes.io/aws-load-balancer-type"            = "external"
    "service.beta.kubernetes.io/aws-load-balancer-nlb-target-type" = "ip"
    "service.beta.kubernetes.io/aws-load-balancer-scheme"          = var.internet_facing ? "internet-facing" : "internal"
    "service.beta.kubernetes.io/aws-load-balancer-subnets"         = join(",", var.subnet_ids)
  }

  lb_annotations_in_tree = merge(
    {
      "service.beta.kubernetes.io/aws-load-balancer-type"    = "nlb"
      "service.beta.kubernetes.io/aws-load-balancer-subnets" = join(",", var.subnet_ids)
    },
    var.internet_facing ? {} : { "service.beta.kubernetes.io/aws-load-balancer-internal" = "true" }
  )
}

# ---------------------------------------------------------------------------
# The SAME module used by terraform-local. Only the inputs differ:
#   image           -> ECR instead of a local build
#   node_group_name -> your real EKS node group instead of a label we added
#   annotations     -> real AWS load balancer settings
# ---------------------------------------------------------------------------
module "hello_app" {
  source = "../modules/hello-app"

  namespace = var.namespace
  app_name  = var.app_name

  image             = local.image_uri
  image_pull_policy = "IfNotPresent"
  replicas          = var.replicas
  greeting          = var.greeting

  # EKS labels every managed-node-group node with eks.amazonaws.com/nodegroup
  node_group_name = var.node_group_name

  service_type        = "LoadBalancer"
  service_annotations = var.use_lb_controller ? local.lb_annotations_controller : local.lb_annotations_in_tree
  enable_zone_spread  = true
}
