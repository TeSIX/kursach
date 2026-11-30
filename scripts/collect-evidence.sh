#!/usr/bin/env bash
# Collects text evidence without collecting secrets.
set -Eeuo pipefail

role="${1:-}"
if [[ "$role" != "client" && "$role" != "server" && "$role" != "gateway" ]]; then
  echo "Использование: sudo $0 <client|server|gateway>" >&2
  exit 2
fi
if [[ "${EUID}" -ne 0 ]]; then
  echo "Запустите через sudo." >&2
  exit 1
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$ROOT_DIR/evidence/$(date +%Y%m%d-%H%M%S)-${role}"
mkdir -p "$OUT_DIR"

{
  echo "Role: $role"
  echo "Collected: $(date --iso-8601=seconds)"
  echo
  echo '### ip -br address'; ip -br address
  echo
  echo '### ip route'; ip route
  echo
  echo '### resolv.conf'; grep -E '^(nameserver|search)' /etc/resolv.conf || true
  echo
  echo '### hostnamectl'; hostnamectl || true
} > "$OUT_DIR/network.txt"

if [[ "$role" == "server" ]]; then
  {
    echo '### apache2 status'; systemctl --no-pager --full status apache2 || true
    echo
    echo '### local health check'; curl -i --max-time 5 http://127.0.0.1/health.php || true
  } > "$OUT_DIR/web-server.txt"
elif [[ "$role" == "gateway" ]]; then
  {
    echo '### nftables ruleset'; nft list ruleset || true
    echo
    echo '### Suricata NFQUEUE status'; systemctl --no-pager --full status suricata-nfqueue || true
    echo
    echo '### Recent Suricata alerts'; tail -n 50 /var/log/suricata/fast.log 2>/dev/null || true
  } > "$OUT_DIR/gateway-security.txt"
else
  {
    echo '### DNS check'; command -v dig >/dev/null && dig +short @10.0.0.1 opnsense.org || true
    echo
    echo '### DMZ health check'; curl -i --max-time 5 http://172.16.0.50/health.php || true
  } > "$OUT_DIR/client-check.txt"
fi

echo "Текстовые подтверждения сохранены: $OUT_DIR"
echo "Перед добавлением этих файлов в отчёт проверьте, что в них нет лишних личных данных."
