# PortfolioMigratorFailed

Alerta: o Job `portfolio-api-migrate` (ns `apps`) falhou ou esta ativo ha mais de 10 min.

## Por que o sync fica bloqueado
O Job esta no sync-wave `-1`; o Deployment da API e todo recurso de wave `>= 0` do `root-app` (palpitai, Jobs de provision, infra) so aplicam depois que o Job concluir. Job `Failed` = Argo `Degraded` = o sync para ali. Efeito colateral aceito (D-221-1): os pods antigos da API continuam servindo (`maxUnavailable: 0`), mas nada novo e aplicado ate resolver.

## Diagnostico (somente leitura)
1. `kubectl -n apps get job portfolio-api-migrate` e `kubectl -n apps describe job portfolio-api-migrate` (Events: `BackoffLimitExceeded`, `DeadlineExceeded`, ImagePullBackOff).
2. Logs: `kubectl -n apps logs job/portfolio-api-migrate --all-containers` (ou Grafana/Loki, service `portfolio-api-migrate`). Falhas de seed listam `table/slug/field: rule`, sem valores.
3. Causas comuns: Secret `portfolio-api-migrator` ausente/errado (CreateContainerConfigError, auth), imagem sem `dist/database/migrator/main.js` (digest antigo), `ASSETS_BASE_URL` rejeitada pelo validador, NetworkPolicy bloqueando 5432/DNS, pg-main indisponivel, migracao com erro.

## Mitigacao
Reverter o commit de bump do digest da API no repo GitOps: `git revert <sha-do-bump>` via PR (rollback exige o gate do dono). O digest anterior recria o Job com a imagem anterior, cujas migracoes ja estao aplicadas e cujo seed e idempotente; o Job conclui e o sync destrava. Nao usar `kubectl delete job` nem editar o deploy a mao (o Argo recriaria o Job com o mesmo spec).
Depois abrir TASK de causa raiz.
