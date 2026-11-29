# portfolio (web)

Deploy GitOps do portfólio (`portfolio-eobryandev-2.0`).

- **URL**: https://eobryandev.synit.top (DNS via TF `cloudflare_record.eobryandev`)
- **Imagem**: `phx.ocir.io/axidysriu3ae/portfolio-web@sha256:<digest>`, somente por digest (nunca `:latest`/`newTag`). O pipeline `web-deploy.yml` (repo da app) faz o bump do `digest` em `kustomization.yaml` (`images[]`) via `kustomize edit set image`.
- **App atual**: Next.js (monorepo `apps/web`), sem Secret de app, sem migrate. A API (`portfolio-api`) ainda nao existe.

## Arquivos

| Arquivo | Conteudo |
|---|---|
| `web.yaml` | ServiceAccount `portfolio-web` (sem token), Deployment endurecido, Service, IngressRoute (host `eobryandev.synit.top`, sem rota de API) |
| `flags.yaml` | ConfigMap `portfolio-flags` (`FEATURE_CONTENT_API`, `FEATURE_STORY_SECTION`), injetado via `envFrom` |
| `middleware.yaml` | Traefik `InFlightReq` `portfolio-inflight` (amount 50), usado no IngressRoute |
| `kustomization.yaml` | `resources` + `images[]` com digest (editado pelo pipeline) |

## Endurecimento (SR-K8S-1/2, NFR-C3)

- `runAsNonRoot`, uid/gid 1001, `allowPrivilegeEscalation: false`, `capabilities.drop: [ALL]`, seccomp `RuntimeDefault`, `readOnlyRootFilesystem: true`.
- `emptyDir` em `/tmp` (64Mi) e `/app/apps/web/.next/cache` (256Mi); `ephemeral-storage` requests 128Mi / limits 512Mi.
- Probes: `startupProbe` e `livenessProbe` em `/healthz`, `readinessProbe` em `/readyz` (porta `http`).
- `preStop` com acao nativa `sleep` (5 s; K8s >= 1.30, o cluster roda 1.36), `terminationGracePeriodSeconds: 30`.
- Rollout inalterado: 1 replica, `maxSurge: 1`, `maxUnavailable: 0`.

## Variaveis e flags

`API_BASE_URL`, `API_VERSION=1`, `API_TIMEOUT_MS=1500` e `CONTENT_REVALIDATE_SECONDS=300` sao placeholders: a API nao existe ainda e
`FEATURE_CONTENT_API=false` impede qualquer chamada. As flags ficam `"false"` ate a API e o smoke de producao (ADR 0012); ligar = commit GitOps em `flags.yaml`
(muda so o ConfigMap: reinicie o pod, p.ex. `kubectl rollout restart`, pois `envFrom` e' lido no start).

Rollback: `git revert` do commit de merge (passa pelo gate de rollback).

## Banco reservado (futuro blog)

Database `eobryandev-portifolio` + role `eobryandev_portifolio_app`
provisionados via `manifests/provision-portfolio.yaml` (mesmo padrão do
palpitai). Credencial no Secret `portfolio-db` (ns `databases`, imperativo):

```bash
PORT_PW=$(tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32)
kubectl -n databases exec pg-main-1 -c postgres -- \
  psql -U postgres -d postgres -tAc "ALTER ROLE eobryandev_portifolio_app WITH PASSWORD '$PORT_PW';"
kubectl -n databases create secret generic portfolio-db \
  --from-literal=username=eobryandev_portifolio_app \
  --from-literal=password="$PORT_PW" \
  --from-literal=dbname=eobryandev-portifolio \
  --from-literal=host=pg-main-rw \
  --from-literal=port=5432 \
  --from-literal=url="postgresql://eobryandev_portifolio_app:$PORT_PW@pg-main-rw:5432/eobryandev-portifolio"
```

## Telemetria

`OTEL_*` já injetado no Deployment (endpoint do collector central).
Logs: Loki `{namespace="apps"}` · Traces: Tempo `resource.service.name = "portfolio-web"`.
