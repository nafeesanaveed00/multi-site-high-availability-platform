variable "name" {
  description = "Site identifier, also the namespace name (e.g. site-a)."
  type        = string
}

variable "display_name" {
  description = "Human-readable site name."
  type        = string
}

variable "subnet" {
  description = "Logical site subnet (documentation label on the namespace)."
  type        = string
}

variable "endpoint_ip" {
  description = "Site endpoint IP on the site's logical network."
  type        = string
}

variable "role" {
  description = "primary or backup."
  type        = string
}

variable "quota" {
  description = "Hard resource limits for the whole site namespace."
  type        = map(string)
  default = {
    "pods"            = "6"
    "requests.cpu"    = "500m"
    "requests.memory" = "256Mi"
    "limits.cpu"      = "1"
    "limits.memory"   = "512Mi"
    "services"        = "3"
  }
}
