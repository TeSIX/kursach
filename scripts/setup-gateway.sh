#!/usr/bin/env bash
# Installs and configures Debian as an nftables + Suricata NGFW.
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib.sh
source "$ROOT_DIR/scripts/lib.sh"
wan=''; lan=''; dmz=''; apply=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --wan-interface) wan="${2:?}"; shift ;;
    --lan-interface) lan="${2:?}"; shift ;;
    --dmz-interface) dmz="${2:?}"; shift ;;
    --apply-network) apply=true ;;
    -h|--help) echo "Использование: sudo $0 --wan-interface ens33 --lan-interface ens34 --dmz-interface ens35 [--apply-network]"; exit 0 ;;
    *) echo "Неизвестная опция: $1" >&2; exit 2 ;;
  esac
  shift
done
[[ -n "$wan" && -n "$lan" && -n "$dmz" ]] || { echo 'Укажите --wan-interface, --lan-interface и --dmz-interface.' >&2; exit 2; }
require_root
require_debian
apply_gateway_network "$apply" "$wan" "$lan" "$dmz"

log 'Установка nftables, Unbound и Suricata'
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y nftables unbound suricata suricata-update curl ca-certificates dnsutils iproute2

log 'Включение маршрутизации IPv4'
cat > /etc/sysctl.d/99-debian-ngfw.conf <<'SYSCTL'
net.ipv4.ip_forward = 1
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
SYSCTL
sysctl --system >/dev/null

log 'Настройка Unbound'
install -d -m 0755 /etc/unbound/unbound.conf.d
cp "$ROOT_DIR/gateway/unbound.conf" /etc/unbound/unbound.conf.d/ngfw-lab.conf
systemctl enable --now unbound

log 'Настройка пользовательских правил Suricata'
install -d -m 0755 /etc/suricata/rules
install -m 0644 "$ROOT_DIR/suricata/local.rules" /etc/suricata/rules/local.rules
python3 - /etc/suricata/suricata.yaml <<'PY'
from pathlib import Path
import re, sys
p=Path(sys.argv[1]); text=p.read_text()
text, count = re.subn(r'^(\s*HOME_NET:\s*).+$', r'\1"[10.0.0.0/24,172.16.0.0/24]"', text, flags=re.M)
if count == 0:
    raise SystemExit('Не найдена строка HOME_NET в /etc/suricata/suricata.yaml')
p.write_text(text)
PY
if command -v suricata-update >/dev/null 2>&1; then
  suricata-update --local /etc/suricata/rules/local.rules || warn 'suricata-update завершился с ошибкой. Проверьте доступ WAN и повторите: sudo suricata-update --local /etc/suricata/rules/local.rules'
fi

log 'Настройка nftables и NAT'
mkdir -p /etc/nftables
sed -e "s/__WAN_IF__/${wan}/g" -e "s/__LAN_IF__/${lan}/g" -e "s/__DMZ_IF__/${dmz}/g" "$ROOT_DIR/gateway/nftables.conf.template" > /etc/nftables.conf
nft -c -f /etc/nftables.conf
systemctl enable nftables
systemctl restart nftables

log 'Запуск Suricata в inline-режиме NFQUEUE'
systemctl disable --now suricata.service 2>/dev/null || true
cat > /etc/systemd/system/suricata-nfqueue.service <<'SERVICE'
[Unit]
Description=Suricata inline IPS via NFQUEUE 0
After=network-online.target nftables.service
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/bin/suricata -c /etc/suricata/suricata.yaml -q 0 --pidfile /run/suricata-nfqueue.pid
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
SERVICE
systemctl daemon-reload
systemctl enable --now suricata-nfqueue
sleep 2
systemctl --no-pager --full status suricata-nfqueue || true

echo
log 'Готово'
echo "WAN=$wan, LAN=$lan, DMZ=$dmz"
ip -br address
echo 'Проверьте правила: sudo nft list ruleset'
echo 'Проверьте IPS: sudo systemctl status suricata-nfqueue'
echo 'WAN-адрес для Kali отображён выше. Внешний HTTP будет опубликован на <WAN-IP>:8080 после запуска веб-сервера DMZ.'
