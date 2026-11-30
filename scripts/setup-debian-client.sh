#!/usr/bin/env bash
# Prepares a LAN client for benign connectivity and DNS tests.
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
      echo "Использование: sudo $0 [--apply-network --interface ens33 --ip 10.0.0.10/24 --gateway 10.0.0.1 --dns 10.0.0.1]"; exit 0 ;;
    *) echo "Неизвестная опция: $1" >&2; exit 2 ;;
  esac
  shift
done

require_root
require_debian
apply_network_if_requested "$apply" "$iface" "$cidr" "$gateway" "$dns"

log "Установка средств диагностики"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y curl ca-certificates dnsutils iputils-ping traceroute

log "Текущая адресация"
ip -br address
ip route
printf '\nDNS: '; grep -E '^nameserver' /etc/resolv.conf || true

echo
printf 'Готово. Выполните: sudo ./install.sh check client\n'
