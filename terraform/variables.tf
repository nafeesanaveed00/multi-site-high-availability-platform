variable "kubeconfig_path" {
  description = "Path to the kubeconfig for the K3s cluster (written by Ansible, mode 0600)."
  type        = string
  default     = "~/.kube/config"
}

variable "kube_context" {
  description = "Kubeconfig context to use."
  type        = string
  default     = "default"
}

variable "sites" {
  description = "Simulated sites. Each becomes an isolated namespace with its own quota and default-deny network policy."
  type = map(object({
    display_name = string
    subnet       = string
    endpoint_ip  = string
    role         = string
  }))
  default = {
    "site-a" = {
      display_name = "Site A"
      subnet       = "172.16.10.0/24"
      endpoint_ip  = "172.16.10.10"
      role         = "primary"
    }
    "site-b" = {
      display_name = "Site B"
      subnet       = "172.16.20.0/24"
      endpoint_ip  = "172.16.20.10"
      role         = "backup"
    }
  }

  validation {
    condition     = alltrue([for s in values(var.sites) : can(cidrhost(s.subnet, 0)) && contains(["primary", "backup"], s.role)])
    error_message = "Each site needs a valid CIDR subnet and a role of primary or backup."
  }
}
