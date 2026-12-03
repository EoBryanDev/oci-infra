# PortfolioMigratorFailed

Alertas `PortfolioMigratorFailed` (Job falhou, sem tentativa concluida) e `PortfolioMigratorStuck` (Job ativo ha mais de 10 min) para o Job `portfolio-api-migrate` (ns `apps`).

Notificacao: `severity: critical`, sem rota propria; cai na rota default do Alertmanager, receiver `telegram`
(`kube-prometheus.yaml`). Verificado em 2026-12-03: regra carregada (`health: ok`), Prometheus com 1 Alertmanager
ativo e config viva com `route.receiver: telegram` (as subrotas so desviam InfoInhibitor, AlwaysFree* e Watchdog).

## Por que o sync fica bloqueado
O Job esta no sync-wave `3` (pg-main e wave 1, Jobs provision wave 2, Applications de infra sem anotacao = wave 0); o Deployment da API esta no wave `4`. Job `Failed` = Argo `Degraded` = o sync do `root-app` para antes de aplicar recursos de wave `>= 4`. Os Applications de wave 0/1 e os provision (wave 2) ja foram aplicados e nao sao afetados. Os pods antigos da API continuam servindo (`maxUnavailable: 0`).

## Diagnostico (somente leitura)
1. `kubectl -n apps get job portfolio-api-migrate` e `kubectl -n apps describe job portfolio-api-migrate` (Events: `BackoffLimitExceeded`, `DeadlineExceeded`, ImagePullBackOff).
2. Logs: `kubectl -n apps logs job/portfolio-api-migrate --all-containers` (ou Grafana/Loki, service `portfolio-api-migrate`). Falhas de seed listam `table/slug/field: rule`, sem valores.
3. Causas comuns: Secret `portfolio-api-migrator` ausente/errado (CreateContainerConfigError, auth), imagem sem `dist/database/migrator/main.js` (digest antigo), `ASSETS_BASE_URL` rejeitada pelo validador, NetworkPolicy bloqueando 5432/DNS, pg-main indisponivel, migracao com erro.

## Mitigacao
Reverter o commit de bump do digest da API no repo GitOps: `git revert <sha-do-bump>` via PR (rollback exige o gate do dono). O digest anterior recria o Job com a imagem anterior, cujas migracoes ja estao aplicadas e cujo seed e idempotente; o Job conclui e o sync destrava. Nao usar `kubectl delete job` nem editar o deploy a mao (o Argo recriaria o Job com o mesmo spec).
Depois abrir TASK de causa raiz.
