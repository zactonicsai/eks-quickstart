output "ecr_repository_url" {
  description = "Push your image here"
  value       = var.create_ecr_repository ? aws_ecr_repository.app[0].repository_url : "(using externally provided image)"
}

output "image_deployed" {
  value = local.image_uri
}

output "website_url" {
  description = "Public address of the app (DNS can take another minute to work)"
  value       = "http://${module.hello_app.load_balancer_address}"
}

output "handy_commands" {
  value = <<-EOT
    kubectl -n ${var.namespace} get pods -o wide
    kubectl -n ${var.namespace} get svc ${var.app_name}
    kubectl -n ${var.namespace} logs -l app=${var.app_name} --tail=50
    kubectl -n ${var.namespace} port-forward svc/${var.app_name} 8080:80
  EOT
}
