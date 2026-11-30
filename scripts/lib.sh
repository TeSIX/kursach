#!/usr/bin/env bash
# Shared helper functions. This file is sourced by other scripts.
set -Eeuo pipefail
require_root() { [[ "${EUID}" -eq 0 ]] || { echo 'Запустите через sudo или root.' >&2; exit 1; }; }
require_debian() {
  [[ -r /etc/os-release ]] || { echo 'Не удалось определить ОС.' >&2; exit 1; }
  . /etc/os-release
  [[ "${ID:-}" == debian || "${ID_LIKE:-}" == *debian* ]] || { echo "Сценарий рассчитан на Debian. Обнаружено: ${PRETTY_NAME:-unknown}" >&2; exit 1; }
}
log() { printf '\n==> %s\n' "$*"; }
warn() { printf '\nВНИМАНИЕ: %s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }
validate_ipv4_cidr() { [[ "$1" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}/([0-9]|[12][0-9]|3[0-2])$ ]]; }
validate_ipv4() { [[ "$1" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; }

apply_network_if_requested() {
  local apply="$1" iface="$2" cidr="$3" gateway="$4" dns="$5"
  [[ "$apply" == true ]] || return 0
  [[ -n "$iface" && -n "$cidr" && -n "$gateway" && -n "$dns" ]] || { echo 'Для --apply-network укажите --interface, --ip, --gateway и --dns.' >&2; exit 2; }
  validate_ipv4_cidr "$cidr" || { echo "Неверный адрес: $cidr" >&2; exit 2; }
  validate_ipv4 "$gateway" || { echo "Неверный gateway: $gateway" >&2; exit 2; }
  validate_ipv4 "$dns" || { echo "Неверный DNS: $dns" >&2; exit 2; }
  ip link show "$iface" >/dev/null 2>&1 || { echo "Интерфейс $iface не найден. Выполните ip -br a" >&2; exit 2; }
  warn "Будет изменён интерфейс $iface: $cidr, шлюз $gateway, DNS $dns. Не запускайте по SSH."
  read -r -p 'Продолжить? [yes/NO]: ' answer
  [[ "$answer" == yes ]] || { echo 'Отменено.'; return 0; }
  mkdir -p /root/ngfw-lab-backup
  local stamp; stamp="$(date +%Y%m%d-%H%M%S)"
  if have nmcli && nmcli -t -f DEVICE device status | grep -Fxq "$iface"; then
    local conn
    conn="$(nmcli -t -f NAME,DEVICE connection show --active | awk -F: -v d="$iface" '$2==d {print $1; exit}')"
    [[ -n "$conn" ]] || conn="ngfw-lab-${iface}"
    if nmcli connection show "$conn" >/dev/null 2>&1; then
      nmcli connection modify "$conn" ipv4.method manual ipv4.addresses "$cidr" ipv4.gateway "$gateway" ipv4.dns "$dns" ipv6.method disabled
    else
      nmcli connection add type ethernet ifname "$iface" con-name "$conn" ipv4.method manual ipv4.addresses "$cidr" ipv4.gateway "$gateway" ipv4.dns "$dns" ipv6.method disabled
    fi
    nmcli connection up "$conn"
  elif [[ -f /etc/network/interfaces ]]; then
    cp -a /etc/network/interfaces "/root/ngfw-lab-backup/interfaces.${stamp}"
    mkdir -p /etc/network/interfaces.d
    local address="${cidr%/*}" prefix="${cidr#*/}" netmask
    netmask="$(python3 - "$prefix" <<'PY'
import ipaddress, sys
print(ipaddress.ip_network('0.0.0.0/'+sys.argv[1]).netmask)
PY
)"
    cat > "/etc/network/interfaces.d/ngfw-lab-${iface}.cfg" <<CFG
# Managed by Debian NGFW laboratory script.
auto ${iface}
iface ${iface} inet static
    address ${address}
    netmask ${netmask}
    gateway ${gateway}
    dns-nameservers ${dns}
CFG
    grep -Eq '^\s*source(-directory)?\s+/etc/network/interfaces\.d' /etc/network/interfaces || printf '\nsource-directory /etc/network/interfaces.d\n' >> /etc/network/interfaces
    if have ifreload; then ifreload -a; else systemctl restart networking || warn 'Файл создан. Перезагрузите ВМ из консоли.'; fi
  else
    warn 'Сетевой менеджер не распознан. Адреса не изменены.'
  fi
}

apply_gateway_network() {
  local apply="$1" wan="$2" lan="$3" dmz="$4"
  [[ "$apply" == true ]] || return 0
  for nic in "$wan" "$lan" "$dmz"; do ip link show "$nic" >/dev/null 2>&1 || { echo "Интерфейс $nic не найден. Выполните ip -br link" >&2; exit 2; }; done
  [[ "$wan" != "$lan" && "$wan" != "$dmz" && "$lan" != "$dmz" ]] || { echo 'Интерфейсы WAN, LAN и DMZ должны быть разными.' >&2; exit 2; }
  warn "Будут настроены WAN=$wan (DHCP), LAN=$lan (10.0.0.1/24), DMZ=$dmz (172.16.0.1/24). Запускайте только из консоли ВМ."
  read -r -p 'Продолжить? [yes/NO]: ' answer
  [[ "$answer" == yes ]] || { echo 'Отменено.'; return 0; }
  mkdir -p /root/ngfw-lab-backup
  local stamp; stamp="$(date +%Y%m%d-%H%M%S)"
  if have nmcli; then
    configure_nm() {
      local nic="$1" con="$2" method="$3" address="${4:-}" gateway="${5:-}" dns="${6:-}"
      nmcli connection delete "$con" >/dev/null 2>&1 || true
      if [[ "$method" == auto ]]; then
        nmcli connection add type ethernet ifname "$nic" con-name "$con" ipv4.method auto ipv6.method disabled
      else
        nmcli connection add type ethernet ifname "$nic" con-name "$con" ipv4.method manual ipv4.addresses "$address" ${gateway:+ipv4.gateway "$gateway"} ${dns:+ipv4.dns "$dns"} ipv6.method disabled
      fi
      nmcli connection up "$con"
    }
    configure_nm "$wan" ngfw-wan auto
    configure_nm "$lan" ngfw-lan manual 10.0.0.1/24 '' 10.0.0.1
    configure_nm "$dmz" ngfw-dmz manual 172.16.0.1/24 '' 172.16.0.1
  elif [[ -f /etc/network/interfaces ]]; then
    cp -a /etc/network/interfaces "/root/ngfw-lab-backup/interfaces.${stamp}"
    mkdir -p /etc/network/interfaces.d
    cat > /etc/network/interfaces.d/99-ngfw-lab.cfg <<CFG
# Managed by Debian NGFW laboratory script.
auto ${wan}
iface ${wan} inet dhcp

auto ${lan}
iface ${lan} inet static
    address 10.0.0.1
    netmask 255.255.255.0

auto ${dmz}
iface ${dmz} inet static
    address 172.16.0.1
    netmask 255.255.255.0
CFG
    grep -Eq '^\s*source(-directory)?\s+/etc/network/interfaces\.d' /etc/network/interfaces || printf '\nsource-directory /etc/network/interfaces.d\n' >> /etc/network/interfaces
    if have ifreload; then ifreload -a; else systemctl restart networking || warn 'Файлы созданы. Перезагрузите ВМ из консоли.'; fi
  else
    warn 'Сетевой менеджер не распознан. Настройте WAN/LAN/DMZ вручную согласно README.'
  fi
}
