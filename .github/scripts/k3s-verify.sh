#!/usr/bin/env bash
# Roda NO MASTER (como root, via modulo `script` do Ansible com become).
# Sai 0 somente se: versao do k3s == esperada, todos os nos Ready e todas as
# Applications do Argo Synced+Healthy. Caso contrario sai 1 (o CI tenta de novo).
# Uso: k3s-verify.sh <k3s_version esperada, ex: v1.37.2+k3s1>
set -uo pipefail

expected="${1:?versao esperada obrigatoria}"
rc=0

echo "== k3s --version"
ver="$(k3s --version 2>&1 | head -n1)"
echo "$ver"
case "$ver" in
  *"k3s version ${expected} "*) ;;
  *) echo "versao divergente (esperada ${expected})"; rc=1 ;;
esac

echo "== nodes"
if ! k3s kubectl get nodes -o wide; then
  echo "API indisponivel"
  exit 1
fi
not_ready="$(k3s kubectl get nodes --no-headers | awk '$2 != "Ready"' | wc -l)"
total_nodes="$(k3s kubectl get nodes --no-headers | wc -l)"
if [ "$total_nodes" -eq 0 ] || [ "$not_ready" -ne 0 ]; then
  echo "nos nao Ready: $not_ready de $total_nodes"
  rc=1
fi

echo "== Argo applications"
k3s kubectl get applications.argoproj.io -A || rc=1
apps="$(k3s kubectl get applications.argoproj.io -A --no-headers \
  -o custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status 2>/dev/null)"
total_apps="$(printf '%s\n' "$apps" | grep -c . || true)"
bad_apps="$(printf '%s\n' "$apps" | awk 'NF && !($2 == "Synced" && $3 == "Healthy")' | wc -l)"
if [ "$total_apps" -eq 0 ] || [ "$bad_apps" -ne 0 ]; then
  echo "applications fora de Synced/Healthy: $bad_apps de $total_apps"
  rc=1
fi

exit "$rc"
