# ---------------------------------------------------------------------------
# 1. Build the image, exactly like "docker build ./app"
# ---------------------------------------------------------------------------
resource "docker_image" "web" {
  name = var.image_name

  build {
    context    = "${path.module}/../app"
    dockerfile = "Dockerfile"
    tag        = [var.image_name]
  }

  # Rebuild only when something in ../app actually changed.
  triggers = {
    dir_sha1 = sha1(join("", [for f in fileset("${path.module}/../app", "**") : filesha1("${path.module}/../app/${f}")]))
  }
}

# ---------------------------------------------------------------------------
# 2. (kind mode only) Copy the image INTO the cluster's nodes.
#
# Why: in single-node (kubeadm) mode the cluster shares Docker's image store,
# so a locally built image just works. In kind mode each "node" is its own
# container with its own image store, so the image must be loaded in or the
# pods fail with ImagePullBackOff.
#
# terraform_data is the modern replacement for the old null_resource.
# ---------------------------------------------------------------------------
resource "terraform_data" "kind_load" {
  count = var.kind_mode ? 1 : 0

  triggers_replace = [docker_image.web.image_id]

  provisioner "local-exec" {
    command = "kind load docker-image ${var.image_name} --name ${var.kind_cluster_name}"
  }
}
