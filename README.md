# oci-infra

## Bucket publico de assets `eobryandev` (EOB-249)

Um unico bucket (`us-phoenix-1`, `ObjectReadWithoutList`, Standard, versionamento com
lifecycle de 30 dias para versoes anteriores) para os assets publicos de TODOS os projetos
pessoais do dono. Terraform: `terraform/modules/oci/public-assets.tf`; URL base no output
`public_assets_base_url` (`https://objectstorage.<region>.oraclecloud.com/n/<namespace>/b/eobryandev/o/`).

**Todo objeto do bucket e legivel por qualquer pessoa na internet** (listagem negada, mas a URL
funciona). O prefixo NAO e fronteira de seguranca. Escrita: somente a identidade pessoal do dono;
nenhum usuario de servico, chave, PAR ou CORS (a policy de backup e escopada a `pg-backups`).

### Checklist de upload (SR-BKT-4/5/6)

1. Somente assets publicos curados (imagens publicadas). Nunca backups, exports, state,
   documentos, CVs com telefone/endereco ou qualquer coisa nao referenciada pelo seed/app.
2. Cada projeto usa o seu proprio prefixo; projeto novo = prefixo novo, nunca bucket novo.
   Chave: `portfolio-eobryandev-2.0/<kind>/<slug>.<ext>` (o app pode acrescentar `.<hash8>`
   antes da extensao). Imagem alterada = chave nova (cache busting), nao sobrescrever.
3. `--content-type` explicito e somente da allowlist: `image/webp`, `image/png`, `image/jpeg`,
   `image/avif`. Nunca `image/svg+xml`, `text/html` ou `application/octet-stream`.
4. Remover EXIF/XMP/GPS antes do upload (re-encodar a imagem) e conferir o resultado.
5. Maximo 500 KB por arquivo (WebP/AVIF pre-comprimido); o bucket divide os 20 GB Always Free
   com `pg-backups`.
6. Upload com `--no-overwrite`, p.ex.:
   `oci os object put --bucket-name eobryandev --name portfolio-eobryandev-2.0/<kind>/<slug>.<ext> --file <arquivo> --content-type image/webp --no-overwrite`
7. Revisao periodica: o dono lista o bucket com a propria credencial e sinaliza qualquer chave
   fora de um prefixo de projeto conhecido. Defacement: restaurar a versao anterior do objeto
   (janela de 30 dias).
