# Runbook: upgrade do K3s (master)

Versão alvo: `k3s_version` em `ansible/group_vars/all.yml` (hoje `v1.37.2+k3s1`).
Instalações novas já usam a versão pinada; nós existentes só mudam com a tag `k3s_upgrade`.

## Antes (janela de manutenção, requer gate `infra` do owner)
1. Avisar a janela: a API e as cargas do master ficam indisponíveis durante o restart do k3s (nó único = downtime).
2. Backup do datastore e do token:
   `sudo cp -a /var/lib/rancher/k3s/server /root/k3s-server-backup-$(date +%F)` (ou `k3s etcd-snapshot save` se etcd) e copiar `node-token`.
3. Anotar a versão atual: `k3s --version` e o unit atual (`systemctl cat k3s`).
4. Dry-run obrigatório: `ansible-playbook ansible/site.yml --tags k3s_upgrade --limit k3s_master --check --diff`.
   Conferir que as flags (node-ip, advertise-address, node-external-ip, tls-san, flannel-iface) batem com o unit atual.

## Aplicar
Executado pelo owner: mesmo comando sem `--check`. Depois, `kubectl get nodes` e confirmar Argo `Synced/Healthy`.
Workers: atualizar depois do master (reinstalar o agent com `INSTALL_K3S_VERSION` igual), um por vez.

## Rollback
Reinstalar a versão anterior anotada: `curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION=<anterior> sh -s - server <mesmas flags>`.
Se o datastore foi migrado e não sobe, parar o k3s e restaurar o backup do passo 2, depois reinstalar a versão anterior.
Downgrade de minor não é suportado sem restaurar o backup.
