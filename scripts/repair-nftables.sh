#!/usr/bin/env bash
# Repairs the nftables configuration for the fixed laboratory interface map.
# Run as root inside Debian-NGFW after the initial setup script reported nft errors.
set -Eeuo pipefail

[[ "${EUID}" -eq 0 ]] || { echo 'Запустите от root.' >&2; exit 1; }
for nic in ens33 ens34 ens35; do
  ip link show "$nic" >/dev/null 2>&1 || { echo "Не найден интерфейс $nic." >&2; exit 1; }
done

backup="/etc/nftables.conf.before-repair.$(date +%Y%m%d-%H%M%S)"
[[ -f /etc/nftables.conf ]] && cp -a /etc/nftables.conf "$backup"

cat > /etc/nftables.conf <<'NFT'
#!/usr/sbin/nft -f
flush ruleset

table inet filter {
    chain input {
        type filter hook input priority filter; policy drop;
        ct state established,related accept
        iifname "lo" accept
        ip protocol icmp accept
        iifname "ens33" udp sport 67 udp dport 68 accept
        iifname "ens34" udp dport 53 accept
        iifname "ens34" tcp dport 53 accept
        iifname "ens35" udp dport 53 accept
        iifname "ens35" tcp dport 53 accept
        iifname "ens34" tcp dport 22 accept
    }

    chain forward {
        type filter hook forward priority filter; policy drop;
        ct state established,related accept
        iifname "ens33" oifname "ens35" ip daddr 172.16.0.50 tcp dport 80 accept
        iifname "ens34" oifname "ens35" ip daddr 172.16.0.50 tcp dport { 80, 443 } accept
        iifname "ens34" oifname "ens33" tcp dport { 80, 443 } accept
        iifname "ens35" oifname "ens33" tcp dport { 80, 443 } accept
        iifname "ens34" oifname "ens33" ip protocol icmp accept
    }
}

table ip nat {
    chain prerouting {
        type nat hook prerouting priority dstnat; policy accept;
        iifname "ens33" tcp dport 8080 dnat to 172.16.0.50:80
    }

    chain postrouting {
        type nat hook postrouting priority srcnat; policy accept;
        oifname "ens33" ip saddr 10.0.0.0/24 masquerade
        oifname "ens33" ip saddr 172.16.0.0/24 masquerade
    }
}
NFT

nft -c -f /etc/nftables.conf
systemctl enable nftables
systemctl restart nftables
printf 'nftables исправлен. Резервная копия прежнего файла: %s\n' "$backup"
nft list ruleset
