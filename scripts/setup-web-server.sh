#!/usr/bin/env bash
# Installs the intentionally simple DMZ web server.
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib.sh
source "$ROOT_DIR/scripts/lib.sh"

apply=false; iface=""; cidr=""; gateway=""; dns=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply-network) apply=true ;;
    --interface) iface="${2:?}"; shift ;;
    --ip) cidr="${2:?}"; shift ;;
    --gateway) gateway="${2:?}"; shift ;;
    --dns) dns="${2:?}"; shift ;;
    -h|--help)
      echo "Использование: sudo $0 [--apply-network --interface ens33 --ip 172.16.0.50/24 --gateway 172.16.0.1 --dns 172.16.0.1]"; exit 0 ;;
    *) echo "Неизвестная опция: $1" >&2; exit 2 ;;
  esac
  shift
done

require_root
require_debian
apply_network_if_requested "$apply" "$iface" "$cidr" "$gateway" "$dns"

log "Установка Apache2 и PHP"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y apache2 php libapache2-mod-php curl ca-certificates

log "Создание тестовой страницы DMZ"
install -d -m 0755 /var/www/html
cat > /var/www/html/index.html <<'HTML'
<!doctype html>
<html lang="ru"><head><meta charset="utf-8"><title>NGFW laboratory — DMZ</title></head>
<body><h1>DMZ web server</h1><p>NGFW + IDS/IPS laboratory stand is ready.</p></body></html>
HTML

cat > /var/www/html/health.php <<'PHP'
<?php
header('Content-Type: application/json; charset=utf-8');
echo json_encode(['status' => 'ok', 'service' => 'apache2', 'zone' => 'dmz'], JSON_UNESCAPED_UNICODE);
PHP

systemctl enable --now apache2
systemctl --no-pager --full status apache2 || true

log "Локальная проверка"
curl --fail --silent --show-error http://127.0.0.1/health.php || true

echo
printf 'Готово. Адрес сервера должен быть 172.16.0.50; опубликованный адрес: http://<WAN-IP-DEBIAN-NGFW>:8080/\n'
