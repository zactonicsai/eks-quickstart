# NOTE ON NAMES: the Kubernetes provider now prefers the versioned resource
# names (kubernetes_namespace_v1, kubernetes_deployment_v1, ...). The old
# un-suffixed names still work but print a deprecation warning. The "_v1" is the
# Kubernetes API version the resource maps to, so the name tells you exactly
# which API you are calling.

locals {
  labels = {
    "app"                          = var.app_name
    "app.kubernetes.io/name"       = var.app_name
    "app.kubernetes.io/managed-by" = "terraform"
  }
}

resource "kubernetes_namespace_v1" "app" {
  count = var.create_namespace ? 1 : 0

  metadata {
    name   = var.namespace
    labels = local.labels
  }
}

resource "kubernetes_deployment_v1" "app" {
  metadata {
    name      = var.app_name
    namespace = var.namespace
    labels    = local.labels
  }

  spec {
    replicas = var.replicas

    selector {
      match_labels = { app = var.app_name }
    }

    strategy {
      type = "RollingUpdate"
      rolling_update {
        max_surge       = "1"
        max_unavailable = "0"
      }
    }

    template {
      metadata {
        labels = local.labels
      }

      spec {
        # >>> The line that puts the pod in a NODE GROUP <<<
        # Local: we add this label to the Docker Desktop worker nodes ourselves.
        # EKS:   AWS adds it to every managed-node-group node automatically.
        node_selector = {
          (var.node_group_label_key) = var.node_group_name
        }

        dynamic "topology_spread_constraint" {
          for_each = var.enable_zone_spread ? [1] : []
          content {
            max_skew           = 1
            topology_key       = "topology.kubernetes.io/zone"
            when_unsatisfiable = "ScheduleAnyway"
            label_selector {
              match_labels = { app = var.app_name }
            }
          }
        }

        container {
          name              = "web"
          image             = var.image
          image_pull_policy = var.image_pull_policy

          port {
            name           = "http"
            container_port = 3000
          }

          env {
            name  = "PORT"
            value = "3000"
          }
          env {
            name  = "GREETING"
            value = var.greeting
          }

          resources {
            requests = { cpu = "50m", memory = "64Mi" }
            limits   = { cpu = "200m", memory = "128Mi" }
          }

          liveness_probe {
            http_get {
              path = "/healthz"
              port = 3000
            }
            initial_delay_seconds = 5
            period_seconds        = 10
          }

          readiness_probe {
            http_get {
              path = "/healthz"
              port = 3000
            }
            initial_delay_seconds = 3
            period_seconds        = 5
          }

          security_context {
            allow_privilege_escalation = false
            read_only_root_filesystem  = true
            run_as_non_root            = true
            capabilities { drop = ["ALL"] }
            run_as_user     = 1000
            run_as_group    = 1000
          }
        }
      }
    }
  }

  wait_for_rollout = true

  depends_on = [kubernetes_namespace_v1.app]
}

resource "kubernetes_service_v1" "app" {
  metadata {
    name        = var.app_name
    namespace   = var.namespace
    labels      = local.labels
    annotations = var.service_annotations
  }

  spec {
    type     = var.service_type
    selector = { app = var.app_name }

    port {
      name        = "http"
      port        = 80
      target_port = 3000
      protocol    = "TCP"
      node_port   = var.service_type == "NodePort" ? var.node_port : null
    }
  }

  wait_for_load_balancer = var.service_type == "LoadBalancer" ? var.wait_for_load_balancer : false

  depends_on = [kubernetes_namespace_v1.app]
}
