#!/usr/bin/env bash
# Safe validation script: it does not scan ranges or exploit applications.
set -Eeuo pipefail

usage() {
  cat <<'USAGE'
Использование:
  bash scripts/check-lab.sh client [--gateway 10.0.0.1] [--server 172.16.0.50] [--dns 10.0.0.1]
  bash scripts/check-lab.sh external [--wan-ip 192.168.1.10] [--wan-port 8080]
USAGE
}
role="${1:-}"
if [[ -z "$role" ]]; then
  usage
  exit 2
fi
if [[ "$role" == "-h" || "$role" == "--help" ]]; then
  usage
  exit 0
fi
shift || true

gateway="10.0.0.1"; server="172.16.0.50"; dns="10.0.0.1"; wan_ip="192.168.1.10"; wan_port="8080"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --gateway) gateway="${2:?}"; shift ;;
    --server) server="${2:?}"; shift ;;
    --dns) dns="${2:?}"; shift ;;
    --wan-ip) wan_ip="${2:?}"; shift ;;
    --wan-port) wan_port="${2:?}"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Неизвестная опция: $1" >&2; exit 2 ;;
  esac
  shift
done

check() {
  local title="$1"; shift
  echo
  echo "===== $title ====="
  if "$@"; then echo "[OK]"; else echo "[НЕ ПРОЙДЕНО]"; fi
}

case "$role" in
  client)
    check "Маршрут по умолчанию" ip route show default
    check "Доступность Debian-NGFW LAN" ping -c 2 -W 2 "$gateway"
    check "Доступность веб-сервера DMZ" curl --connect-timeout 5 --fail --silent --show-error "http://${server}/health.php"
    if command -v dig >/dev/null 2>&1; then
      check "DNS через Unbound" dig +short @"$dns" opnsense.org
    else
      echo "dig не установлен: запустите setup-debian-client.sh"
    fi
    ;;
  external)
    base="http://${wan_ip}:${wan_port}"
    check "Публикация WAN:8080 → DMZ:80" curl --connect-timeout 5 --fail --silent --show-error "$base/"
    check "Событие IDS для безопасного URI /ids-test" curl --connect-timeout 5 --silent --show-error -o /dev/null -w 'HTTP %{http_code}\n' "$base/ids-test"
    echo
    echo "===== Проверка IPS-маркера sqli-test ====="
    echo "Ожидается: соединение будет прервано или не вернёт штатный HTTP-ответ, а в Debian-NGFW появится drop-событие sid:9000002."
    if curl --connect-timeout 5 --max-time 8 --silent --show-error -o /dev/null -w 'HTTP %{http_code}\n' "$base/?q=sqli-test"; then
      echo "[ВНИМАНИЕ] Запрос получил ответ. Проверьте: Netmap (IPS), интерфейс DMZ, действие drop и загрузку local.rules."
    else
      echo "[OK] Соединение не прошло штатно; проверьте Alerts в Debian-NGFW для подтверждения причины."
    fi
    ;;
  *) usage; exit 2 ;;
esac
