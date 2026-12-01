variable "zone_name" {
  type        = string
  description = "Zona DNS na Cloudflare (ex: synit.top)"
}

variable "lb_public_ip" {
  type        = string
  description = "IP público do OCI LB (vem do módulo oci)"
}

variable "argo_subdomain" {
  type        = string
  default     = "argo"
  description = "Subdomínio do ArgoCD (ex: argo -> argo.synit.top)"
}

variable "grafana_subdomain" {
  type        = string
  default     = "grafana"
  description = "Subdomínio do Grafana (ex: grafana -> grafana.synit.top)"
}

variable "palpitai_subdomain" {
  type        = string
  default     = "palpitai"
  description = "Subdomínio do PalpitAI (ex: palpitai -> palpitai.synit.top)"
}

variable "eobryandev_subdomain" {
  type        = string
  default     = "eobryandev"
  description = "Subdomínio do portfólio (ex: eobryandev -> eobryandev.synit.top)"
}

variable "image_rate_limit_requests" {
  type        = number
  default     = 30
  description = "Requests por IP a cada 10 s em /_next/image antes do bloqueio de 10 s"
}

variable "hsts_max_age" {
  type        = number
  default     = 86400 # 1 dia; subir para 15552000 (6 meses) em follow-up apos 1-2 semanas de HTTPS verificado
  description = "HSTS max-age em segundos"
}
