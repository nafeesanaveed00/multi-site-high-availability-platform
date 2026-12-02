output "site_namespaces" {
  description = "Namespaces created for each simulated site."
  value       = { for k, m in module.site : k => m.namespace }
}

output "site_endpoints" {
  description = "Site endpoint (externalIP:port) that HAProxy health-checks."
  value       = { for k, v in var.sites : k => "${v.endpoint_ip}:80" }
}
