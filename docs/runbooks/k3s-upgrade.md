# Runbook: upgrade do K3s (master)

Versão alvo: `k3s_version` em `ansible/group_vars/all.yml` (hoje `v1.37.2+k3s1`).
Instalações novas usam a versão pinada; nós existentes só mudam com a tag `k3s_upgrade`.
O worker já está em v1.37.2: nenhuma ação necessária nele.
Todos os comandos Ansible abaixo rodam de dentro de `ansible/` (`cd ansible`) para carregar o `ansible.cfg`.

## Forma suportada: workflow `K3s Master Upgrade`
Actions > "K3s Master Upgrade" > Run workflow (`.github/workflows/k3s-upgrade.yml`).
1. Rode primeiro com `mode=dry-run`: check + diff, versão/unit vivos e comparação automática das flags (falha em qualquer diferença; tabela no resumo do job).
2. Com o dry-run verde, rode com `mode=apply`. O dry-run roda de novo e o job `apply` só começa após a aprovação do environment `infra` (Required reviewers). O apply faz o backup no master (k3s parado, `/var/backups/k3s-<run_id>.tgz`, 0600 root, não vira artifact), o upgrade e a verificação (nó Ready e Argo Synced/Healthy, até 10 min; falha no timeout).
3. Pré-requisitos no repo: secret `SSH_PRIVATE_KEY`, variável `K3S_MASTER_HOST` (IP/DNS do master) e o environment `infra`.
4. Falhou? Veja a seção Rollback abaixo. O backup fica no master (copie para fora, criptografado, quando possível).

Os passos abaixo são o FALLBACK manual (e a referência do que o workflow automatiza).

## Janela e gate
Requer o gate `infra` do owner. Janela estimada: 15 a 25 min; nó único = API e cargas do master indisponíveis durante o restart.

## Antes
1. Anotar a versão atual (`k3s --version`) e o unit vivo: `systemctl cat k3s`.
2. Dry-run obrigatório, com o k3s ainda LIGADO (assim abortar aqui não deixa a API fora): `cd ansible` e rodar o playbook `site.yml` com `--tags k3s_upgrade --limit k3s_master --check --diff`.
   O modo check não executa o shell; a task de debug imprime `k3s_server_flags`.
   Compare essa saída com o `ExecStart` de `systemctl cat k3s` no master. ABORTAR se houver QUALQUER diferença (flags completas vieram em commit posterior à primeira instalação; as flags do unit vivo não estão confirmadas).
3. Parar o k3s (`sudo systemctl stop k3s`) para um backup consistente. O `sqlite3` não vem instalado por padrão no Ubuntu; não usar `cp -a` com o banco em uso. Se abortar daqui em diante, religar com `sudo systemctl start k3s`.
4. Backup de: `/etc/systemd/system/k3s.service`, `/etc/systemd/system/k3s.service.env`, `/etc/rancher/k3s/` e a pasta inteira `/var/lib/rancher/k3s/server/` (db, tls, cred e o node-token).
   Copiar para FORA do host, criptografado, com permissão 600 (o token dá acesso de join ao cluster). Nunca commitar.

## Aplicar
Executado pelo owner: mesmo comando sem `--check`. Depois: `kubectl get nodes` (Ready) e Argo Synced/Healthy.
Critério de abortar/rollback: nó não Ready ou Argo sem sincronizar após 10 min.

## Rollback
Reinstalar a versão anterior anotada: `curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION=<anterior> sh -s - server <mesmas flags do unit anotado>`.
Se o datastore não sobe: parar o k3s, restaurar o backup (db, token, unit, env, /etc/rancher/k3s) e reinstalar a versão anterior.
Downgrade de minor não é suportado sem restaurar o backup.
