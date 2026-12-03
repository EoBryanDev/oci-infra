# oci-infra

## Bootstrap do token Cloudflare

O Terraform não consegue conceder permissões ao próprio token (ovo e galinha), então este passo é manual e único.

1. Cloudflare → Manage Account → Account API Tokens → token `github-cicd-eobryandev`.
2. Permissões (escopo: zona `synit.top`):
   - Zone → DNS → Edit
   - Zone → Zone Settings → Edit
   - Zone → Zone WAF → Edit (rate limiting)
   - Zone → Zone → Read
3. Guardar o valor no secret do GitHub `TF_VAR_CLOUDFLARE_API_TOKEN`.

Sem Zone WAF e Zone Settings Edit, a aplicação falha na borda (rate limit, SSL strict, HSTS).

## Regras de operação

- A aplicação (workflow `terraform.yml`, ação apply) roda só a partir da `main`, depois do merge dos PRs. Rodar a partir de uma branch sem os outros PRs destrói os recursos deles.
- O drift mensal roda em `.github/workflows/terraform-drift.yml` (somente plan).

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

### Upload acidental: remover TODAS as versoes (SR-BKT-6, EOB-336)

Com versionamento, `oci os object delete` sem `--version-id` so cria um delete marker: as versoes
anteriores continuam no bucket por ate 30 dias (lifecycle) e acessiveis por `versionId`. Para algo que
nao devia ser publico, apagar cada versao (inclusive o delete marker) na hora, com a credencial do dono:

```bash
KEY='portfolio-eobryandev-2.0/<kind>/<arquivo>'   # chave exata do objeto
oci os object list-object-versions --bucket-name eobryandev --prefix "$KEY" --all \
  --query "data[?name=='$KEY'].{v:\"version-id\",m:\"is-delete-marker\",t:\"time-modified\"}" --output table
for V in $(oci os object list-object-versions --bucket-name eobryandev --prefix "$KEY" --all \
    --query "join(' ', data[?name=='$KEY'].\"version-id\")" --raw-output); do
  oci os object delete --bucket-name eobryandev --object-name "$KEY" --version-id "$V" --force
done
```

Verificar: a listagem acima volta vazia e a URL publica
(`https://objectstorage.us-phoenix-1.oraclecloud.com/n/<namespace>/b/eobryandev/o/<KEY>`) responde 404.
Se o objeto chegou a ser servido pelo site (`/_next/image`), tambem purgar a URL no cache do Cloudflare
e reiniciar o `portfolio-web` (cache do otimizador em `emptyDir`). Nao depender do lifecycle de 30 dias.
Se for dado pessoal ou credencial, tratar como incidente (rotacionar o que vazou) e abrir TASK.
