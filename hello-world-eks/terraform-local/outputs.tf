output "node_group_nodes" {
  description = "Local nodes we labelled as the node group"
  value       = local.target_nodes
}

output "website_url" {
  description = "Open this after apply"
  value = var.service_type == "NodePort" ? "http://localhost:8080 (kind port mapping)" : "http://localhost"
}

output "load_balancer_address" {
  value = module.hello_app.load_balancer_address
}

output "handy_commands" {
  value = <<-EOT
    kubectl get nodes -L eks.amazonaws.com/nodegroup
    kubectl -n hello-world get pods -o wide
    kubectl -n hello-world get svc hello-world-web
    kubectl -n hello-world port-forward svc/hello-world-web 8080:80
  EOT
}
