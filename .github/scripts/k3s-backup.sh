#!/usr/bin/env bash
# Roda NO MASTER (como root, via modulo `script` do Ansible com become).
# Backup consistente do K3s: para o k3s, empacota, religa o k3s.
# Uso: k3s-backup.sh <run_id>
# O arquivo fica so no host (/var/backups, 0600 root). Nunca imprime conteudo/token.
set -euo pipefail
umask 077

run_id="${1:?run_id obrigatorio}"
case "$run_id" in
  *[!0-9]* | "") echo "run_id invalido" >&2; exit 2 ;;
esac

out="/var/backups/k3s-${run_id}.tgz"
install -d -m 700 /var/backups

paths=(
  etc/systemd/system/k3s.service
  etc/rancher/k3s
  var/lib/rancher/k3s/server
)
[ -f /etc/systemd/system/k3s.service ] || { echo "k3s.service ausente" >&2; exit 1; }
if [ -f /etc/systemd/system/k3s.service.env ]; then
  paths+=(etc/systemd/system/k3s.service.env)
else
  echo "AVISO: /etc/systemd/system/k3s.service.env nao existe; seguindo sem ele"
fi
for p in "${paths[@]}"; do
  [ -e "/$p" ] || { echo "ausente: /$p" >&2; exit 1; }
done

# Qualquer saida (sucesso ou erro) religa o k3s: nunca deixar a API fora.
restart() { systemctl start k3s || echo "FALHA ao religar o k3s" >&2; }
trap restart EXIT

echo "Parando k3s para copia consistente..."
systemctl stop k3s

tar -czf "$out.tmp" -C / "${paths[@]}"
tar -tzf "$out.tmp" > /dev/null
chmod 600 "$out.tmp"
mv "$out.tmp" "$out"

echo "Backup criado no host: $out"
stat -c '%a %U:%G %s bytes' "$out"
sha256sum "$out"
