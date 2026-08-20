output "namespace" {
  value = var.namespace
}

output "service_name" {
  value = kubernetes_service_v1.app.metadata[0].name
}

output "load_balancer_address" {
  description = "Hostname (AWS) or IP (Docker Desktop), whichever the cluster gave us"
  value = try(
    coalesce(
      kubernetes_service_v1.app.status[0].load_balancer[0].ingress[0].hostname,
      kubernetes_service_v1.app.status[0].load_balancer[0].ingress[0].ip,
    ),
    "pending"
  )
}
