# EOB-209 / EOB-207: limites de borda do portfólio.
# A zona continua sendo data source (zone.tf); nada aqui cria ou destrói a zona.

# Rate limit em /_next/image (otimizador de imagens, custo de CPU na origem).
# Free plan: 1 regra por zona, periodo fixo de 10 s, bloqueio de 10 s, contagem por IP.
# Em 2026-12-01 o repo nao tinha nenhum ruleset gerenciado. No provider v4 o create FALHA
# (nao substitui) se a zona ja tiver um entrypoint na fase http_ratelimit. Antes do 1o apply:
#   GET /zones/<zone_id>/rulesets/phases/http_ratelimit/entrypoint   (404 = livre; 200 = existe)
# Se existir, importar em vez de criar:
#   terraform import module.cloudflare.cloudflare_ruleset.image_rate_limit zone/<zone_id>/<ruleset_id>
# Escopo: a expressao Free-plan valida NAO e escopada por host (sem http.host/starts_with),
# entao tambem limita outros apps Next.js da zona (30 req/10s por IP+colo, aceito).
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
    expression  = "(http.request.uri.path eq \"/_next/image\")"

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
      max_age            = var.hsts_max_age # default 1 dia; subir p/ 15552000 em follow-up apos 1-2 semanas de HTTPS validado
      include_subdomains = false
      preload            = false
      nosniff            = false
    }
  }
}
