#!/usr/bin/env bash
# Enable Suricata inline IPS on the already configured Debian-NGFW laboratory.
# Fixed map: WAN ens33, LAN ens34, DMZ ens35.
set -Eeuo pipefail

[[ "${EUID}" -eq 0 ]] || { echo 'Запустите от root.' >&2; exit 1; }

printf '\n==> Installing/validating Suricata\n'
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y suricata suricata-update

printf '\n==> Installing safe local laboratory rules\n'
install -d -m 0755 /etc/suricata/rules
cat > /etc/suricata/rules/lab-local.rules <<'RULES'
# Safe lab-only IPS rules. Kali is in VMnet8; destination is the web server after DNAT.
alert http 192.168.74.0/24 any -> 172.16.0.50 80 (msg:"LAB IDS: test URI requested"; flow:established,to_server; http.uri; content:"/ids-test"; nocase; sid:9000001; rev:1;)
drop http 192.168.74.0/24 any -> 172.16.0.50 80 (msg:"LAB IPS: test marker blocked"; flow:established,to_server; http.uri; content:"sqli-test"; nocase; sid:9000002; rev:1;)
RULES
suricata-update --local /etc/suricata/rules/lab-local.rules

printf '\n==> Checking Suricata configuration\n'
suricata -T -c /etc/suricata/suricata.yaml

printf '\n==> Preparing nftables queue rules\n'
backup="/etc/nftables.conf.before-suricata.$(date +%Y%m%d-%H%M%S)"
cp -a /etc/nftables.conf "$backup"
python3 - /etc/nftables.conf <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
t = p.read_text()
repl = {
    'iifname "ens33" oifname "ens35" ip daddr 172.16.0.50 tcp dport 80 accept':
    'iifname "ens33" oifname "ens35" ip daddr 172.16.0.50 tcp dport 80 queue num 0 bypass',
    'iifname "ens34" oifname "ens35" ip daddr 172.16.0.50 tcp dport { 80, 443 } accept':
    'iifname "ens34" oifname "ens35" ip daddr 172.16.0.50 tcp dport { 80, 443 } queue num 0 bypass',
    'iifname "ens34" oifname "ens33" tcp dport { 80, 443 } accept':
    'iifname "ens34" oifname "ens33" tcp dport { 80, 443 } queue num 0 bypass',
    'iifname "ens35" oifname "ens33" tcp dport { 80, 443 } accept':
    'iifname "ens35" oifname "ens33" tcp dport { 80, 443 } queue num 0 bypass',
}
for old, new in repl.items():
    incorrect = new.replace(' queue num 0 bypass', ' queue num 0 flags bypass')
    if old in t:
        t = t.replace(old, new, 1)
    elif incorrect in t:
        t = t.replace(incorrect, new, 1)
    elif new in t:
        pass
    else:
        raise SystemExit('Не найдены ожидаемые правила nftables; проверьте имена интерфейсов и конфигурацию.')

# HTTP payload packets are normally marked as established after the TCP handshake.
# Queue matching rules must therefore precede the conntrack established accept rule.
start = t.index('    chain forward {')
end = t.index('\n    }\n}\n\ntable ip nat', start) + len('\n    }')
block = t[start:end]
state = '        ct state established,related accept\n'
if state not in block:
    raise SystemExit('Не найдена conntrack-строка в цепочке forward.')
block = block.replace(state, '', 1)
last_queue = block.rfind('queue num 0 bypass')
if last_queue == -1:
    raise SystemExit('Не найдены queue-правила в цепочке forward.')
line_end = block.index('\n', last_queue)
block = block[:line_end + 1] + state + block[line_end + 1:]
t = t[:start] + block + t[end:]
p.write_text(t)
PY
nft -c -f /etc/nftables.conf

printf '\n==> Creating Suricata NFQUEUE service\n'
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
sleep 3
systemctl --no-pager --full status suricata-nfqueue

printf '\n==> Activating nftables queue rules\n'
systemctl restart nftables
printf 'Suricata IPS enabled. nftables backup: %s\n' "$backup"
printf 'Test from Kali: curl -i http://192.168.74.205:8080/ids-test\n'
printf 'Then test drop: curl -i "http://192.168.74.205:8080/?q=sqli-test"\n'
printf 'View events: tail -n 50 /var/log/suricata/fast.log\n'
