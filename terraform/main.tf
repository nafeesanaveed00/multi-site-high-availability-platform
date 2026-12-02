# Terraform provisions the per-site Kubernetes "infrastructure layer":
# namespace (with Pod Security Admission "restricted"), resource quota,
# default container limits and a default-deny network policy.
# The application itself is deployed on top of this by Kustomize
# (kubernetes/overlays/<site>), see scripts/deploy.sh.
#
# Terraform cannot create the VMware VM itself here: VMware Workstation has
# no supported Terraform provider/API in this lab. See docs/limitations.md.

provider "kubernetes" {
  config_path    = pathexpand(var.kubeconfig_path)
  config_context = var.kube_context
}

module "site" {
  source   = "./modules/site"
  for_each = var.sites

  name         = each.key
  display_name = each.value.display_name
  subnet       = each.value.subnet
  endpoint_ip  = each.value.endpoint_ip
  role         = each.value.role
}
