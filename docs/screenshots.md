# Реальные кадры для второй главы

Используйте скриншоты, полученные только из своего стенда. Перед добавлением в отчёт закройте пароли, токены и личные данные.

| Рисунок | Что показать | Что должно быть видно |
|---|---|---|
| Рисунок 3 | VMware Virtual Network Editor | VMnet8 NAT `192.168.74.0/24`, VMnet1 Host-only `10.0.0.0/24`, VMnet2 Host-only `172.16.0.0/24` |
| Рисунок 4 | `ip -br address` на Debian-NGFW | Три интерфейса: WAN, LAN `10.0.0.1`, DMZ `172.16.0.1` |
| Рисунок 5 | `sudo nft list ruleset` | Правила сегментации, NAT и `dnat` WAN:8080 → 172.16.0.50:80 |
| Рисунок 6 | `sudo systemctl status suricata-nfqueue` | Активная служба Suricata inline IPS |
| Рисунок 7 | `sudo tail -n 50 /var/log/suricata/fast.log` | События `sid:9000001` и `sid:9000002`; для второго события — действие drop |

Можно дополнить работу скринами вывода `bash scripts/check-lab.sh client` и `bash scripts/check-lab.sh external --wan-ip <IP>`.
