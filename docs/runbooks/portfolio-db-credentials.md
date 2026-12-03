# Credenciais do banco do portfolio (O1, O2, rotacao SR-SEC-3)

Passos do dono (D-221-2, EOB-336). Agentes nunca veem valores: tudo roda no shell do dono, com o
historico desligado, e o valor vai de uma variavel direto para o `kubectl` via stdin. Nunca `echo`,
nunca `--from-literal` com senha/URL (fica no argv = lista de processos e no historico).

| Secret | ns | Chaves | Quem le |
|---|---|---|---|
| `portfolio-db-ro` | `databases` | `username,password,dbname,host,port` | Job `provision-portfolio-ro-gN` (fonte do role `eobryandev_portifolio_ro`) |
| `portfolio-db` | `databases` | ver `k8s/apps/apps/portfolio/README.md` | fonte do role dono `eobryandev_portifolio_app` |
| `portfolio-api` | `apps` | `DATABASE_URL` (role ro) | Deployment `portfolio-api` (`envFrom`, lido so no start) |
| `portfolio-api-migrator` | `apps` | `DATABASE_URL` (role dono) | Job `portfolio-api-migrate` |

Regras comuns:
- `kubectl apply --server-side --field-manager=owner` sempre (apply client-side copia o Secret inteiro na
  anotacao `last-applied-configuration`).
- Valor secreto so por `printf '%s' "$VAR" | kubectl create secret ... --from-file=CHAVE=/dev/stdin`
  (`printf` e builtin, nao aparece no argv; `%s` nao acrescenta `\n`, ao contrario de `<<<`). So uma chave
  por comando pode vir de stdin; as demais nao sao secretas e ficam em `--from-literal`.
- Senhas so `[A-Za-z0-9]`, 32 caracteres: a URL nao precisa de encoding e o Job recusa outra coisa.
- `set +o history` e bash; em zsh, prefixe cada linha com espaco (`HIST_IGNORE_SPACE`) ou use `fc -p`.

## O1 - criar `portfolio-db-ro` (uma vez; recusa sobrescrever)

```bash
set +o history
if kubectl -n databases get secret portfolio-db-ro -o name >/dev/null 2>&1; then
  echo "portfolio-db-ro ja existe: O1 nao sobrescreve. Para trocar a senha use a rotacao (R1-R4)." >&2
else
  RO_PW=$(tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32)
  printf '%s' "$RO_PW" | kubectl -n databases create secret generic portfolio-db-ro \
    --from-file=password=/dev/stdin \
    --from-literal=username=eobryandev_portifolio_ro \
    --from-literal=dbname=eobryandev-portifolio \
    --from-literal=host=pg-main-rw.databases.svc.cluster.local \
    --from-literal=port=5432 \
    --dry-run=client -o yaml | kubectl apply --server-side --field-manager=owner -f -
  unset RO_PW
fi
set -o history
```

Depois o Job GitOps `provision-portfolio-ro-gN` (app `pg-main`, wave 3) cria o role e aplica a senha.
Por que O1 recusa: re-executar O1 trocava o Secret mas NAO a senha do role (o Job ja estava `Complete`, nao
roda de novo, e o template e imutavel); o O2 seguinte copiava a senha nova para `apps` e a API quebrava no
proximo restart.

## O2 - copias em `apps` (idempotente, deriva da fonte)

Sobrescrever aqui e intencional: as copias sempre devem igualar a fonte em `databases`.

```bash
set +o history
H=pg-main-rw.databases.svc.cluster.local:5432/eobryandev-portifolio
Q='sslmode=require&uselibpqcompat=true'
RO_PW=$(kubectl -n databases get secret portfolio-db-ro -o jsonpath='{.data.password}' | base64 -d)
printf '%s' "postgresql://eobryandev_portifolio_ro:$RO_PW@$H?$Q" | \
  kubectl -n apps create secret generic portfolio-api --from-file=DATABASE_URL=/dev/stdin \
  --dry-run=client -o yaml | kubectl apply --server-side --field-manager=owner -f -
OWN_PW=$(kubectl -n databases get secret portfolio-db -o jsonpath='{.data.password}' | base64 -d)
printf '%s' "postgresql://eobryandev_portifolio_app:$OWN_PW@$H?$Q" | \
  kubectl -n apps create secret generic portfolio-api-migrator --from-file=DATABASE_URL=/dev/stdin \
  --dry-run=client -o yaml | kubectl apply --server-side --field-manager=owner -f -
unset RO_PW OWN_PW H Q
set -o history
```

## Rotacao do role ro (SR-SEC-3)

Quando: suspeita de exposicao e no minimo anual. Ordem pensada para que a API nunca fique com uma senha
que o banco ainda nao conhece por mais que o intervalo R2 -> R3.

1. **R1 (dono) - nova senha so no Secret fonte.** Confirme antes que o Job atual terminou
   (`kubectl -n databases get jobs | grep provision-portfolio-ro` mostra um unico `-gN`, `Complete`).
   Mesmo comando do O1 sem o
   `if` (aqui a sobrescrita e o objetivo):
   ```bash
   set +o history
   RO_PW=$(tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32)
   printf '%s' "$RO_PW" | kubectl -n databases create secret generic portfolio-db-ro \
     --from-file=password=/dev/stdin \
     --from-literal=username=eobryandev_portifolio_ro \
     --from-literal=dbname=eobryandev-portifolio \
     --from-literal=host=pg-main-rw.databases.svc.cluster.local \
     --from-literal=port=5432 \
     --dry-run=client -o yaml | kubectl apply --server-side --field-manager=owner -f -
   unset RO_PW
   set -o history
   ```
   Nada muda no banco ainda (nenhum Job roda); a API segue com a senha antiga.
2. **R2 (PR GitOps, dono faz merge) - aplicar no role.** Em
   `k8s/apps/infra/postgres/manifests/provision-portfolio-ro.yaml`, incrementar o sufixo do nome
   (`provision-portfolio-ro-gN` -> `-gN+1`) e nada mais. O Argo (app `pg-main`) cria o Job novo, que roda
   uma vez e grava o verificador SCRAM da senha nova; o prune apaga o Job anterior. Confirmar:
   `kubectl -n databases get job provision-portfolio-ro-gN+1` = `Complete` e
   `kubectl -n databases logs job/provision-portfolio-ro-gN+1` termina com `provision portfolio-ro OK`.
   A partir daqui conexoes NOVAS da API com a senha antiga falham; as ja abertas no pool seguem.
3. **R3 (dono, logo apos R2) - copia e restart.** Rodar so o bloco `portfolio-api` do O2, depois
   `kubectl -n apps rollout restart deployment/portfolio-api` e
   `kubectl -n apps rollout status deployment/portfolio-api` (`envFrom` so e lido no start;
   `maxUnavailable: 0` mantem o pod antigo ate o novo ficar pronto).
4. **R4 - verificar.** `/readyz` pronto, nenhum `password authentication failed` no Loki
   (`{namespace="databases"} |= "eobryandev_portifolio_ro"` e `{namespace="apps", service_name="portfolio-api"}`).

Falhas:
- Job de R2 falhou (p.ex. senha fora de `[A-Za-z0-9]{24,}`): o role mantem a senha antiga e a copia em `apps`
  ainda e a antiga, entao a API segue funcionando. Corrigir o Secret (R1) e incrementar o sufixo de novo.
  O app `pg-main` fica `Degraded` ate la (alerta de sync do Argo).
- API sem conectar depois de R3: a copia diverge da fonte; repetir R3. Nao reverter o PR de R2 (o Job
  antigo voltaria a rodar com o Secret atual, sem efeito util).

Nao usar `kubectl exec ... psql -c "ALTER ROLE ... PASSWORD '...'"`: a senha vai para o argv e, se o
comando falhar, para o log do Postgres (`log_min_error_statement` = `error` por padrao; o csvlog do CNPG
vai para stdout -> Loki). O Job envia so o verificador SCRAM.

## Role dono (`portfolio-db` / `portfolio-api-migrator`)

Pendente (fora do EOB-336): o procedimento do `k8s/apps/apps/portfolio/README.md` ainda usa `kubectl exec`
com a senha no argv e `--from-literal`. Rotacao segura = mesmo padrao deste runbook (Job GitOps com
verificador SCRAM + sufixo de geracao), seguida do bloco `portfolio-api-migrator` do O2. O Job do migrator
le o Secret a cada execucao, nao ha Deployment a reiniciar.
