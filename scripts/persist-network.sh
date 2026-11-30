#!/usr/bin/env bash
# Persists the Debian-NGFW interface configuration through ifupdown.
set -Eeuo pipefail

[[ "${EUID}" -eq 0 ]] || { echo 'Запустите от root.' >&2; exit 1; }
[[ -f /etc/network/interfaces ]] || { echo 'Файл /etc/network/interfaces не найден.' >&2; exit 1; }

backup="/etc/network/interfaces.before-ngfw.$(date +%Y%m%d-%H%M%S)"
cp -a /etc/network/interfaces "$backup"
mkdir -p /etc/network/interfaces.d

cat > /etc/network/interfaces.d/99-ngfw-lab.cfg <<'CFG'
# Debian-NGFW laboratory topology
# WAN: VMware VMnet8 (DHCP)
auto ens33
iface ens33 inet dhcp

# LAN: VMware VMnet1
# Gateway for Debian Client: 10.0.0.1
auto ens34
iface ens34 inet static
    address 10.0.0.1
    netmask 255.255.255.0

# DMZ: VMware VMnet2
# Gateway for Debian Web Server: 172.16.0.1
auto ens35
iface ens35 inet static
    address 172.16.0.1
    netmask 255.255.255.0
CFG

if ! grep -Eq '^\s*source(-directory)?\s+/etc/network/interfaces\.d' /etc/network/interfaces; then
  printf '\nsource-directory /etc/network/interfaces.d\n' >> /etc/network/interfaces
fi

systemctl enable networking
printf 'Сеть сохранена. Резервная копия: %s\n' "$backup"
printf 'Не перезапускайте networking по SSH. Текущие адреса уже активны; новые настройки будут применены при следующей перезагрузке.\n'
cat /etc/network/interfaces.d/99-ngfw-lab.cfg
