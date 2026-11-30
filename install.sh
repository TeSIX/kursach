#!/usr/bin/env bash
# Unified launcher for the Debian NGFW+IDS/IPS laboratory scripts.
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
usage() {
  cat <<'USAGE'
Использование:
  sudo ./install.sh gateway --wan-interface <NIC> --lan-interface <NIC> --dmz-interface <NIC> [--apply-network]
  sudo ./install.sh web-server [опции сети]
  sudo ./install.sh client [опции сети]
  ./install.sh check <client|external> [опции проверки]
  sudo ./install.sh collect <client|server|gateway>

Пример запуска Debian-NGFW:
  sudo ./install.sh gateway --wan-interface ens33 --lan-interface ens34 --dmz-interface ens35 --apply-network
USAGE
}
command_name="${1:-}"
if [[ -z "$command_name" || "$command_name" == '-h' || "$command_name" == '--help' ]]; then usage; exit 0; fi
shift || true
case "$command_name" in
  gateway)    exec "$ROOT_DIR/scripts/setup-gateway.sh" "$@" ;;
  web-server) exec "$ROOT_DIR/scripts/setup-web-server.sh" "$@" ;;
  client)     exec "$ROOT_DIR/scripts/setup-debian-client.sh" "$@" ;;
  check)      exec "$ROOT_DIR/scripts/check-lab.sh" "$@" ;;
  collect)    exec "$ROOT_DIR/scripts/collect-evidence.sh" "$@" ;;
  *) echo "Неизвестная команда: $command_name" >&2; usage >&2; exit 2 ;;
esac
