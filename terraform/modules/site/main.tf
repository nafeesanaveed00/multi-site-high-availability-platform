resource "kubernetes_namespace_v1" "site" {
  metadata {
    name = var.name
    labels = {
      "aegis.lab/site"                             = var.name
      "aegis.lab/site-role"                        = var.role
      "app.kubernetes.io/part-of"                  = "aegis-multi-site-ha"
      "app.kubernetes.io/managed-by"               = "terraform"
      "pod-security.kubernetes.io/enforce"         = "restricted"
      "pod-security.kubernetes.io/enforce-version" = "latest"
      "pod-security.kubernetes.io/warn"            = "restricted"
    }
    annotations = {
      "aegis.lab/display-name" = var.display_name
      "aegis.lab/subnet"       = var.subnet
      "aegis.lab/endpoint"     = "${var.endpoint_ip}:80"
    }
  }
}

resource "kubernetes_resource_quota_v1" "site" {
  metadata {
    name      = "site-quota"
    namespace = kubernetes_namespace_v1.site.metadata[0].name
  }
  spec {
    hard = var.quota
  }
}

resource "kubernetes_limit_range_v1" "site" {
  metadata {
    name      = "site-defaults"
    namespace = kubernetes_namespace_v1.site.metadata[0].name
  }
  spec {
    limit {
      type = "Container"
      default = {
        cpu    = "200m"
        memory = "96Mi"
      }
      default_request = {
        cpu    = "25m"
        memory = "32Mi"
      }
    }
  }
}

# Deny all ingress and egress for every pod in the site unless another policy
# explicitly allows it (the app's own allow policy ships with the manifests).
resource "kubernetes_network_policy_v1" "default_deny" {
  metadata {
    name      = "default-deny-all"
    namespace = kubernetes_namespace_v1.site.metadata[0].name
  }
  spec {
    pod_selector {}
    policy_types = ["Ingress", "Egress"]
  }
}
