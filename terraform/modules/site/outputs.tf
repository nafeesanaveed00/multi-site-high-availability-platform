output "namespace" {
  description = "Name of the site namespace."
  value       = kubernetes_namespace_v1.site.metadata[0].name
}
