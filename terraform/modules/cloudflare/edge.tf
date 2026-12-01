# EOB-209 / EOB-207: limites de borda do portfólio.
# A zona continua sendo data source (zone.tf); nada aqui cria ou destrói a zona.

# Rate limit em /_next/image (otimizador de imagens, custo de CPU na origem).
# Free plan: 1 regra por zona, periodo fixo de 10 s, bloqueio de 10 s, contagem por IP.
# Em 2026-12-01 o repo nao tinha nenhum ruleset gerenciado; se a zona ja tiver uma regra
# criada no dashboard (fase http_ratelimit), este recurso a SUBSTITUI no apply. Conferir no plan.
# Escopo: host do portfolio + path, para nao afetar os outros subdominios da zona.
resource "cloudflare_ruleset" "image_rate_limit" {
  zone_id     = data.cloudflare_zone.this.id
  name        = "portfolio image optimizer rate limit"
  description = "EOB-209: limita /_next/image por IP"
  kind        = "zone"
  phase       = "http_ratelimit"

  rules {
    action      = "block"
    description = "Rate limit /_next/image"
    enabled     = true
    expression  = "(http.host eq \"${var.eobryandev_subdomain}.${var.zone_name}\" and starts_with(http.request.uri.path, \"/_next/image\"))"

    ratelimit {
      characteristics     = ["ip.src", "cf.colo.id"] # free plan: ip + colo
      period              = 10
      requests_per_period = var.image_rate_limit_requests
      mitigation_timeout  = 10
    }
  }
}

# Settings da zona. zone_settings_override NAO cria a zona; so aplica os settings listados
# (os demais ficam como estao). No destroy, o provider restaura os valores originais.
# Import (opcional, antes do 1o apply): terraform import module.cloudflare.cloudflare_zone_settings_override.this <zone_id>
resource "cloudflare_zone_settings_override" "this" {
  zone_id = data.cloudflare_zone.this.id

  settings {
    ssl              = "strict"
    min_tls_version  = "1.2"
    always_use_https = "on"
    security_header {
      enabled            = true
      max_age            = var.hsts_max_age # 6 meses; aumentar so apos validacao
      include_subdomains = false
      preload            = false
      nosniff            = false
    }
  }
}
