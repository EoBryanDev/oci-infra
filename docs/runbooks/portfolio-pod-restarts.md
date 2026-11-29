# PortfolioPodRestarts

Alerta: container de `portfolio-web` ou `portfolio-api` (ns `apps`) reiniciou mais de 3 vezes em 15 min.

1. `kubectl -n apps get pods -l 'app in (portfolio-web,portfolio-api)'` e `kubectl -n apps describe pod <pod>` (Last State, Reason: OOMKilled, Error, probe failed).
2. `kubectl -n apps logs <pod> --previous` (ou Grafana/Loki, filtrando por service).
3. Causas comuns: sonda falhando (portfolio-api: NetworkPolicy bloqueando o kubelet na porta 3001), OOMKilled (limite de memoria), dependencia fora (API para o web).
4. Mitigacao: se comecou apos um deploy, `git revert` do commit de bump no repo GitOps (Argo resincroniza). Nao usar kubectl para alterar o deploy.
