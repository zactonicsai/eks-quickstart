# ---------------------------------------------------------------------------
# 3. Make a "node group" on your laptop.
#
# EKS labels its nodes for you. Docker Desktop does not, so we do it ourselves
# with the SAME label key. After this, the identical nodeSelector works in both
# places - that is the whole point of this exercise.
# ---------------------------------------------------------------------------
data "kubernetes_nodes" "all" {
  # Skipped entirely if you list node names yourself in var.node_names.
  count = length(var.node_names) > 0 ? 0 : 1
}

locals {
  # If the data source ran, use what it found; otherwise use nothing.
  discovered_nodes = length(var.node_names) > 0 ? [] : data.kubernetes_nodes.all[0].nodes

  all_nodes = [for n in local.discovered_nodes : n.metadata[0].name]

  # kind mode: real worker nodes exist, so use those.
  worker_nodes = [
    for n in local.discovered_nodes : n.metadata[0].name
    if lookup(n.metadata[0].labels, "node-role.kubernetes.io/control-plane", null) == null
  ]

  # kubeadm mode: there is only one node and it IS the control plane, so use it.
  # Priority: names you typed in > workers found > the single node found.
  target_nodes = length(var.node_names) > 0 ? var.node_names : (
    length(local.worker_nodes) > 0 ? local.worker_nodes : local.all_nodes
  )
}

resource "kubernetes_labels" "node_group" {
  for_each = toset(local.target_nodes)

  api_version = "v1"
  kind        = "Node"
  force       = true

  metadata {
    name = each.value
  }

  labels = {
    "eks.amazonaws.com/nodegroup" = var.node_group_name
  }
}

# ---------------------------------------------------------------------------
# 4. Deploy the app using the SHARED module (same one terraform-eks uses)
# ---------------------------------------------------------------------------
module "hello_app" {
  source = "../modules/hello-app"

  image             = var.image_name
  image_pull_policy = "IfNotPresent" # never try to download from the internet
  replicas          = var.replicas
  greeting          = var.greeting

  node_group_name = var.node_group_name

  service_type       = var.service_type
  node_port          = var.node_port
  enable_zone_spread = false # laptops do not have availability zones

  depends_on = [
    kubernetes_labels.node_group,
    docker_image.web,
    terraform_data.kind_load,
  ]
}
