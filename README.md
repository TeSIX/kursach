# Debian NGFW + Suricata — учебный стенд

Набор сценариев для практической части курсовой работы «Развёртывание и настройка NGFW + IDS/IPS». Стенд целиком построен на **Debian 13**: роль NGFW выполняет Debian с `nftables`, `Unbound` и `Suricata`; Kali Linux используется только как внешний тестовый узел.

> Не используйте старую ветку инструкции с OPNsense. В этом варианте межсетевой экран, NAT и IDS/IPS настраиваются на Debian-NGFW.

## Топология

| ВМ | Адаптер VMware | Адрес | Роль |
|---|---|---|---|
| Debian-NGFW | VMnet8, VMnet1, VMnet2 | WAN: DHCP из `192.168.74.0/24`; LAN: `10.0.0.1/24`; DMZ: `172.16.0.1/24` | Маршрутизатор, nftables, NAT, Unbound, Suricata IPS |
| Debian Client | VMnet1 | `10.0.0.10/24`, GW/DNS `10.0.0.1` | Узел LAN для проверки доступа |
| Debian Web Server | VMnet2 | `172.16.0.50/24`, GW/DNS `172.16.0.1` | Apache2 в DMZ |
| Kali Linux | VMnet8 | DHCP или статический адрес `192.168.74.0/24` | Контролируемая внешняя проверка |

## Настройка VMware

В Virtual Network Editor должны быть следующие сети:

| Сеть | Тип | Подсеть | DHCP VMware |
|---|---|---|---|
| VMnet8 | NAT | `192.168.74.0/24` | включён |
| VMnet1 | Host-only | `10.0.0.0/24` | выключен |
| VMnet2 | Host-only | `172.16.0.0/24` | выключен |

Подключите адаптеры ВМ:

- **Debian-NGFW**: Adapter 1 → VMnet8 (WAN), Adapter 2 → VMnet1 (LAN), Adapter 3 → VMnet2 (DMZ).
- **Debian Client**: VMnet1.
- **Debian Web Server**: VMnet2.
- **Kali Linux**: VMnet8.

На Debian-NGFW выполните `ip -br link` и запишите имена трёх интерфейсов. Ниже в примерах используются `ens33` (WAN), `ens34` (LAN) и `ens35` (DMZ); у вашей ВМ имена могут быть другими.

## Быстрый запуск

### 1. Подготовить Debian-NGFW

Запускайте команду **в консоли ВМ**, не по SSH: при параметре `--apply-network` будут настроены три интерфейса.

```bash
git clone https://github.com/TeSIX/kursach.git
cd kursach
chmod +x install.sh scripts/*.sh
sudo ./install.sh gateway \
  --wan-interface ens33 --lan-interface ens34 --dmz-interface ens35 \
  --apply-network
```

Сценарий:

- включает маршрутизацию IPv4;
- задаёт WAN через DHCP, LAN `10.0.0.1/24`, DMZ `172.16.0.1/24`;
- устанавливает `nftables`, `unbound`, `suricata`, `suricata-update`;
- создаёт правила NAT, сегментации LAN/DMZ и публикации `WAN:8080 → 172.16.0.50:80`;
- переводит Suricata в inline-режим NFQUEUE и загружает две безопасные учебные сигнатуры.

### 2. Подготовить веб-сервер DMZ

На консоли Debian Web Server:

```bash
git clone https://github.com/TeSIX/kursach.git
cd kursach
chmod +x install.sh scripts/*.sh
sudo ./install.sh web-server \
  --apply-network --interface ens33 \
  --ip 172.16.0.50/24 --gateway 172.16.0.1 --dns 172.16.0.1
```

### 3. Подготовить клиент LAN

На консоли Debian Client:

```bash
git clone https://github.com/TeSIX/kursach.git
cd kursach
chmod +x install.sh scripts/*.sh
sudo ./install.sh client \
  --apply-network --interface ens33 \
  --ip 10.0.0.10/24 --gateway 10.0.0.1 --dns 10.0.0.1
```

### 4. Проверить стенд

На Debian Client:

```bash
sudo ./install.sh check client
sudo ./install.sh collect client
```

На Kali Linux, из папки репозитория:

```bash
bash scripts/check-lab.sh external --wan-ip <WAN-IP-DEBIAN-NGFW> --wan-port 8080
```

Адрес WAN Debian-NGFW отображается после установки командой `ip -br a`. Внешняя проверка отправляет только обычный HTTP-запрос, URI `/ids-test` и строку-маркер `sqli-test`; она не эксплуатирует уязвимость. При работе Suricata второй запрос должен быть отброшен, а запись должна появиться в `/var/log/suricata/fast.log` или `eve.json`.

## Структура

- `install.sh` — единая точка запуска;
- `scripts/setup-gateway.sh` — настройка Debian-NGFW;
- `scripts/setup-web-server.sh` — Apache2/PHP в DMZ;
- `scripts/setup-debian-client.sh` — клиент LAN;
- `scripts/check-lab.sh` — безопасные проверки;
- `scripts/collect-evidence.sh` — сбор текстовых подтверждений;
- `gateway/nftables.conf.template` — шаблон правил nftables;
- `gateway/unbound.conf` — шаблон DNS-резолвера;
- `suricata/local.rules` — учебные сигнатуры Suricata;
- `docs/screenshots.md` — список кадров для отчёта.

## Важно

- Не запускайте сетевые сценарии по SSH: смена адреса оборвёт соединение.
- Не добавляйте в Git реальные пароли, токены, ключи и персональные данные.
- Перед сдачей работы сохраните реальные скриншоты из своего стенда. Макеты не заменяют результаты выполнения команд и журнал Suricata.
