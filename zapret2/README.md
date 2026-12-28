# Прямой маршрут + zapret2 (Debian, без туннеля)

Рекомендуемый вариант для **NAT type D** на Switch: не заворачивать консоль в туннель
(AmneziaWG/Xray/WARP), а оставить весь трафик Switch идущим напрямую через NAT роутера,
а зависание HTTPS OpenPak на ~14–16 КБ обойти на шлюзе официальным
[bol-van/zapret2](https://github.com/bol-van/zapret2) v1.0.9.

## Как это работает

- DPI у провайдера режет TLS ClientHello к `openpak.org` и перенаправленным хостам
  OpenPak — HTTPS-ответы обрываются примерно на 14–16 КБ.
- `zapret2` (`nfqws2` + nftables/NFQUEUE) отправляет фейковый ClientHello с TCP MD5 для
  TCP/443 из hostlist OpenPak.
- QUIC/443 из того же hostlist получает фейковый QUIC Initial.
- UDP `10025`/`10125` (`nncs`, NAT-проверка Nintendo) только ставятся в очередь и
  пропускаются без изменений — без desync-профиля. STUN и P2P идут напрямую.
  `ipfrag`/desync для `nncs` не добавлять: в тестах это ломало UDP-ответы OpenPak.
- Switch Patcher сам прописывает OpenPak-хосты в `/atmosphere/hosts/` на консоли,
  но DNS на шлюзе всё равно перехватывается (см. шаг 5): Switch ходит в том числе
  на недоступный здесь `8.8.8.8`.
- На проверенной сети ответы `nncs` на UDP 10025/10125 приходят и напрямую:
  внешний порт сохраняется и одинаков для всех серверов OpenPak.

## Требования

- Debian 12 как шлюз для Switch (в примерах интерфейс `enp3s0`, шлюз
  `192.168.10.42`, Switch `192.168.10.214`).
- Официальный `zapret2` v1.0.9 (не адаптер/форк).
- Туннели AmneziaWG/Xray/WARP и `openpak-routing` на шлюзе выключены.
- dnsmasq на шлюзе, слушающий `192.168.10.42:53`.

## Установка

### 1. Официальный zapret2 v1.0.9

```sh
cd /tmp
curl -fLO https://github.com/bol-van/zapret2/releases/download/v1.0.9/zapret2-v1.0.9.tar.gz
mkdir -p /opt/zapret2
tar -xzf zapret2-v1.0.9.tar.gz -C /opt/zapret2 --strip-components=1
cd /opt/zapret2
sh install_bin.sh
[ -f /opt/zapret2/config ] || cp /opt/zapret2/config.default /opt/zapret2/config
```

### 2. Overrides конфигурации

Скопируйте `zapret2-openpak.conf` из этого каталога и допишите в конец
`/opt/zapret2/config`:

```sh
# если уже дополняли config, начните с чистого шаблона:
# cp /opt/zapret2/config.default /opt/zapret2/config
cat zapret2-openpak.conf >> /opt/zapret2/config
```

При необходимости поправьте `IFACE_WAN=` (в примере `enp3s0`) под свой интерфейс.
В `NFQWS2_OPT` должны быть два правила (TCP/TLS и UDP/QUIC):

```
--filter-tcp=443 --filter-l7=tls <HOSTLIST> --payload=tls_client_hello --lua-desync=fake:blob=fake_default_tls:tcp_md5:repeats=1 --new
--filter-udp=443 --filter-l7=quic <HOSTLIST> --payload=quic_initial --lua-desync=fake:blob=fake_default_quic:repeats=6
```

### 3. Hostlist из живого профиля OpenPak

```sh
install -m 0755 update-openpak-hostlist.sh /usr/local/sbin/update-openpak-hostlist.sh
/usr/local/sbin/update-openpak-hostlist.sh
```

Скрипт запрашивает `https://openpak.org/api/v1/network/profile?platform=switch`,
собирает все `redirect.suffixes`, `redirect.exact`, ключи `redirect.overrides`,
`openpak.org` и диагностические имена, после чего пишет
`/opt/zapret2/ipset/zapret-hosts-user.txt`. При ошибке загрузки старый hostlist
не перезаписывается.

### 4. Служба systemd

```sh
cp /opt/zapret2/init.d/systemd/zapret2.service /etc/systemd/system/zapret2.service
systemctl daemon-reload
systemctl enable --now zapret2
```

Если старый демон был запущен вручную, сначала остановите его:
`/opt/zapret2/init.d/sysv/zapret2 stop`.

### 5. Шлюз: forwarding, NAT и DNS для Switch

Switch должен использовать этот шлюз как основной (`192.168.10.42`).
Скрипт [`systemd/openpak-gateway-nat.sh`](../systemd/openpak-gateway-nat.sh) включает
`ip_forward`, отключает `send_redirects`, разрешает `FORWARD` и `MASQUERADE` для Switch,
а все его DNS-запросы (UDP/TCP 53, в том числе на `8.8.8.8`) перенаправляет
на dnsmasq шлюза:

```sh
cp ../systemd/openpak-gateway-nat.sh /usr/local/sbin/openpak-gateway-nat.sh
chmod +x /usr/local/sbin/openpak-gateway-nat.sh
cp ../systemd/openpak-gateway-nat.service /etc/systemd/system/openpak-gateway-nat.service
systemctl daemon-reload
systemctl enable --now openpak-gateway-nat
```

IP Switch задан в `openpak-gateway-nat.service` (`SWITCH_IP`) и переопределяется
через окружение. Проверка: `/usr/local/sbin/openpak-gateway-nat.sh status`.
`/etc/sysctl.d/99-openpak-gateway.conf` с `ip_forward=1` и `send_redirects=0` можно
положить дополнительно (скрипт и сам выставляет эти параметры).

### 6. Автообновление hostlist (по желанию)

```sh
cp openpak-hostlist.service openpak-hostlist.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now openpak-hostlist.timer
```

Таймер обновляет hostlist каждые 6 часов (`recheck_after` в профиле OpenPak).

### 7. Отключить старые туннели

```sh
systemctl disable --now awg-quick@awg0 xray openpak-routing \
  xray-subs-update.timer xray-subs-test.timer 2>/dev/null || true
```

Проверьте, что в `iptables -t nat -S`, `ip rule show` и `nft list ruleset`
не осталось правил, заворачивающих трафик Switch в `awg0`/прокси.

## Проверка

```sh
systemctl is-active zapret2 openpak-gateway-nat
pgrep -af nfqws2
nft list table inet zapret2 | grep -E 'tcp dport 443|udp dport|tcp sport 443|udp sport'

curl -4 -sS -m 12 -o /dev/null \
  -w 'openpak.org code=%{http_code} size=%{size_download} time=%{time_total}\n' \
  https://openpak.org/
curl -4 -sS -m 12 -o /dev/null \
  -w 'profile code=%{http_code} size=%{size_download}\n' \
  'https://openpak.org/api/v1/network/profile?platform=switch'
```

Ожидается: `openpak.org` отдаёт ~19 КБ без зависания, профиль — код 200.
В nft есть очереди для TCP/443 и UDP `{443,10025,10125}` (исходящие и ответные).
`nfqws2` запущен с правилами TCP/TLS и UDP/QUIC для OpenPak.

На Switch: шлюз `192.168.10.42`, без VPN/прокси; после проверки сети NAT должен быть
**B или C вместо D**, OpenPak и P2P работают. В `iptables -w -t nat -L PREROUTING -v -n`
должен расти счётчик DNAT :53 для `192.168.10.214`, а в `/var/log/dnsmasq.log` —
появляться запросы Switch.

## Другие платформы

- **OpenWrt 23.05+**: `zapret2` ставится из `/opt/zapret2` с init-скриптом `init.d/openwrt/zapret2` (бинарники под архитектуру роутера собираются через OpenWrt SDK по `docs/compile/build_howto_openwrt.txt` из репозитория `zapret2`; готового пакета в фидах нет). Пошагово — в разделе «Прямой маршрут без туннеля (zapret2)» корневого [`README.md`](../README.md).
- **Keenetic + Entware**: готовый установщик [`keenetic/install-openpak-zapret2.sh`](../keenetic/install-openpak-zapret2.sh) — скачивает свежий релиз сборки [necronicle/zapret2-z2k](https://github.com/necronicle/zapret2-z2k) (официальный `zapret2` v1.0.9 с исправлениями под Keenetic), ставит его в `/opt/zapret2`, настраивает iptables + NFQUEUE на TCP/443, hostlist из [`openpak-hosts.txt`](../openpak-hosts.txt) и по желанию ежедневное обновление hostlist через cron. Нужны Entware и компонент Keenetic «Модули ядра подсистемы Netfilter». Установщик настраивает только OpenPak TCP/443, без UDP/QUIC. Пошагово — в разделе Keenetic корневого [`README.md`](../README.md). Альтернатива с веб-панелью — полный набор [necronicle/z2k](https://github.com/necronicle/z2k) (с нашим установщиком не совместим), либо отдельный Debian-шлюз с `zapret2`, либо туннельная схема.

## Диагностика

- Если OpenPak снова зависает на ~14–16 КБ — проверьте, что hostlist содержит нужное имя
  (`update-openpak-hostlist.sh`) и `nfqws2` реально запущен с `--hostlist=...`.
- Если у Switch «нет интернета», хотя HTTPS работает — это DNS: проверьте, что в
  `iptables -w -t nat -S PREROUTING` есть DNAT :53 для `192.168.10.214` и счётчики растут,
  а в `/var/log/dnsmasq.log` видны его запросы. `8.8.8.8` с этой сети недоступен.
- Если пропал интернет на других устройствах — убедитесь, что в nft-таблице `zapret2`
  очереди только на TCP/443 и UDP `{443,10025,10125}`, без дополнительных desync-правил
  для UDP.
- Если провайдер блокирует UDP до `145.241.199.19`/`145.241.228.207` на `10025/10125`,
  прямой вариант не подойдёт — вернитесь к туннельной схеме из корневого README.
