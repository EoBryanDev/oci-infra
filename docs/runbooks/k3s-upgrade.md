# Runbook: upgrade do K3s (master)

Versão alvo: `k3s_version` em `ansible/group_vars/all.yml` (hoje `v1.37.2+k3s1`).
Instalações novas usam a versão pinada; nós existentes só mudam com a tag `k3s_upgrade`.
O master e o worker já estão em v1.37.2: nenhuma ação de versão necessária hoje.
Todos os comandos Ansible abaixo rodam de dentro de `ansible/` (`cd ansible`) para carregar o `ansible.cfg`.

O instalador nunca é executado via `curl get.k3s.io | sh`: os roles baixam o `install.sh` do
commit da tag pinada (`k3s_install_script_commit`), verificam o sha256 (`k3s_install_script_sha256`)
e só então o executam com `INSTALL_K3S_VERSION`. Um sha256 divergente falha a task antes de executar qualquer coisa.

## Trocar a versão pinada (PR, antes da janela)
1. `k3s_version` no formato `vX.Y.Z+k3sN` (um assert rejeita qualquer outro formato).
2. Commit da tag: `gh api "repos/k3s-io/k3s/git/ref/tags/<k3s_version>" -q .object.sha` -> `k3s_install_script_commit` (as tags do k3s são leves: `.object.type` deve ser `commit`).
3. Hash do instalador: `curl -sfL "https://raw.githubusercontent.com/k3s-io/k3s/<commit>/install.sh" | sha256sum` -> `k3s_install_script_sha256`.
4. O upgrade aceita somente a mesma major e minor igual ou +1; downgrade é rejeitado pelo assert (rollback é manual, ver abaixo).

## Kubeconfig 0600 (EOB-369)
- As flags do Ansible usam `--write-kubeconfig-mode 0600`; o unit vivo do master ainda tem `644` (instalado antes).
- O próximo upgrade de versão regrava o unit com `0600` e o k3s passa a gravar o kubeconfig assim a cada start.
- Até lá, a task `Garantir kubeconfig do K3s só para o root (0600)` (roda no `site.yml` e na tag `k3s_upgrade`) faz o chmod de `/etc/rancher/k3s/k3s.yaml`; um restart do k3s com o unit antigo volta o arquivo para 644 até o próximo run.
- A comparação de flags do workflow aceita SOMENTE este par como diferença esperada (Ansible `--write-kubeconfig-mode 0600` x unit vivo `--write-kubeconfig-mode 644`) e o mostra no resumo como "permitida"; qualquer outra diferença continua falhando. Depois que o unit estiver em 0600 o par deixa de aparecer.
- Com 0600, `kubectl` no master exige `sudo` (os roles Ansible já rodam com `become`).

## Forma suportada: workflow `K3s Master Upgrade`
Actions > "K3s Master Upgrade" > Run workflow (`.github/workflows/k3s-upgrade.yml`).
1. Rode primeiro com `mode=dry-run`: check + diff, versão/unit vivos e comparação automática das flags (falha em qualquer diferença, exceto o par de kubeconfig acima; tabela no resumo do job).
2. Com o dry-run verde, rode com `mode=apply`. O dry-run roda de novo e o job `apply` só começa após a aprovação do environment `infra` (Required reviewers). O apply faz o backup no master (k3s parado, `/var/backups/k3s-<run_id>.tgz`, 0600 root, não vira artifact), o upgrade e a verificação (nó Ready e Argo Synced/Healthy, até 10 min; falha no timeout).
3. Pré-requisitos no repo: secret `SSH_PRIVATE_KEY`, variável `K3S_MASTER_HOST` (IP/DNS do master) e o environment `infra`.
4. Falhou? Veja a seção Rollback abaixo. O backup fica no master (copie para fora, criptografado, quando possível).

Os passos abaixo são o FALLBACK manual (e a referência do que o workflow automatiza).

## Janela e gate
Requer o gate `infra` do owner. Janela estimada: 15 a 25 min; nó único = API e cargas do master indisponíveis durante o restart.

## Antes
1. Anotar a versão atual (`k3s --version`) e o unit vivo: `systemctl cat k3s`.
2. Dry-run obrigatório, com o k3s ainda LIGADO (assim abortar aqui não deixa a API fora): `cd ansible` e rodar o playbook `site.yml` com `--tags k3s_upgrade --limit k3s_master --check --diff`.
   O modo check não executa o instalador; a task de debug imprime `k3s_server_flags`.
   Compare essa saída com o `ExecStart` de `systemctl cat k3s` no master (ou use `python3 .github/scripts/k3s-compare-flags.py <log> <unit>`). ABORTAR se houver QUALQUER diferença além do par de kubeconfig `0600` x `644` descrito acima.
3. Parar o k3s (`sudo systemctl stop k3s`) para um backup consistente. O `sqlite3` não vem instalado por padrão no Ubuntu; não usar `cp -a` com o banco em uso. Se abortar daqui em diante, religar com `sudo systemctl start k3s`.
4. Backup de: `/etc/systemd/system/k3s.service`, `/etc/systemd/system/k3s.service.env`, `/etc/rancher/k3s/` e a pasta inteira `/var/lib/rancher/k3s/server/` (db, tls, cred e o node-token).
   Copiar para FORA do host, criptografado, com permissão 600 (o token dá acesso de join ao cluster). Nunca commitar.

## Aplicar
Executado pelo owner: mesmo comando sem `--check`. Depois, no master: `sudo k3s kubectl get nodes` (Ready) e Argo Synced/Healthy.
Critério de abortar/rollback: nó não Ready ou Argo sem sincronizar após 10 min.

## Rollback
Reinstalar a versão anterior anotada com o instalador pinado DAQUELA versão (nunca `curl | sh`), como root no master:
1. `curl -sfL -o /root/k3s-install.sh "https://raw.githubusercontent.com/k3s-io/k3s/<commit-da-tag-anterior>/install.sh"`
2. `echo "<sha256-do-instalador-anterior>  /root/k3s-install.sh" | sha256sum -c -` (ABORTAR se não for `OK`; os valores anteriores estão no histórico git de `group_vars/all.yml`).
3. `INSTALL_K3S_VERSION='<anterior>' sh /root/k3s-install.sh server <mesmas flags do unit anotado>`.

Se o datastore não sobe: parar o k3s, restaurar o backup (db, token, unit, env, /etc/rancher/k3s) e reinstalar a versão anterior.
Downgrade de minor não é suportado sem restaurar o backup (o playbook rejeita downgrade).
