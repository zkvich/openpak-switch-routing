# OpenPak Switch Routing

Репозиторий описывает два способа настроить роутер/шлюз для Nintendo Switch, чтобы работал OpenPak (eShop) и не ломался P2P/NAT.

> **Актуальная схема (декабрь 2026): self-hosted Rustendo на шлюзе `192.168.10.42`.** Switch ходит через Borealis в режиме Rustendo, шлюз перехватывает адреса Rustendo и отдаёт их локальному бэкенду. OpenPak и `zapret2` на шлюзе сейчас отключены; разделы ниже оставлены как справочный материал. Установка и проверка: [`rustendo/README.md`](rustendo/README.md).

**Исторически использовался прямой маршрут + `zapret2`, без AmneziaWG/Xray/туннеля.** Весь трафик Switch идёт напрямую через обычный NAT роутера, а официальный [bol-van/zapret2](https://github.com/bol-van/zapret2) v1.0.9 обходит DPI провайдера только для TCP/443 (TLS) и UDP/443 (QUIC) из hostlist OpenPak. UDP `10025`/`10125` (`nncs`) только проходят через очередь без изменений, STUN и P2P идут напрямую, поэтому Switch получает **NAT B/C вместо D**.

Второй способ — **туннельная схема** (AmneziaWG/WireGuard/WARP): TCP и UDP к серверам OpenPak заворачиваются в туннель, остальное идёт напрямую. Она нужна только там, где провайдер блокирует UDP до серверов OpenPak или ответы `nncs` напрямую не приходят; туннель (особенно WARP/CGNAT) может давать NAT D.

## Что выбрать

- **Провайдер режет TLS к OpenPak (HTTPS обрывается на ~14–16 КБ), а UDP до `145.241.199.19`/`145.241.228.207` проходит** → прямой маршрут + `zapret2` (раздел ниже).
- **UDP до серверов OpenPak не проходит / ответы `nncs` напрямую не приходят** → туннельный вариант (разделы «Туннельный вариант: …» ниже).

---

## Прямой маршрут + zapret2 (рекомендуется)

Как это работает:

- DPI провайдера режет TLS ClientHello к `openpak.org` и перенаправленным хостам OpenPak — HTTPS-ответы обрываются на ~14–16 КБ (витрина пустая или висит).
- `zapret2` (`nfqws2` + nftables/NFQUEUE) подменяет TCP/443 и UDP/443 из hostlist OpenPak:
  `--filter-tcp=443 --filter-l7=tls <HOSTLIST> --payload=tls_client_hello --lua-desync=fake:blob=fake_default_tls:tcp_md5:repeats=1 --new`
  и `--filter-udp=443 --filter-l7=quic <HOSTLIST> --payload=quic_initial --lua-desync=fake:blob=fake_default_quic:repeats=6`. Полный набор правил — в [`zapret2/zapret2-openpak.conf`](zapret2/zapret2-openpak.conf).
- UDP `10025`/`10125` (`nncs`) только ставятся в очередь и пропускаются без изменений; STUN и P2P идут напрямую, поэтому NAT остаётся **B/C**, а не D. Desync-профиль для `nncs` не добавлять — ломает ответы.
- Switch Patcher v0.4.1+ сам прописывает OpenPak-хосты в `/atmosphere/hosts` на консоли, но DNS-запросы Switch всё равно перехватываются на шлюзе: консоль ходит в том числе на недоступный `8.8.8.8`.
- Шлюз для Switch — обычный локальный адрес (например `192.168.10.42`). Публичный IP VPS вписать в поле шлюза нельзя: шлюз должен быть в той же L2-сети, поэтому туннель (если он вообще нужен) поднимает сам шлюз/роутер, а не Switch.

### Linux-шлюз (Debian, systemd)

Полная инструкция: [`zapret2/README.md`](zapret2/README.md), готовый конфиг: [`zapret2/zapret2-openpak.conf`](zapret2/zapret2-openpak.conf).

1. Установите `zapret2` v1.0.9 из релиза [bol-van/zapret2](https://github.com/bol-van/zapret2) в `/opt/zapret2` (`sh install_bin.sh`).
2. Допишите `zapret2/zapret2-openpak.conf` в конец `/opt/zapret2/config`; при необходимости поправьте `IFACE_WAN` (в примере `enp3s0`):

   ```sh
   cat zapret2/zapret2-openpak.conf >> /opt/zapret2/config
   ```

3. Заполните hostlist OpenPak:

   ```sh
   install -m 0755 zapret2/update-openpak-hostlist.sh /usr/local/sbin/update-openpak-hostlist.sh
   /usr/local/sbin/update-openpak-hostlist.sh
   ```

   Скрипт собирает ~98 хостов из живого профиля `https://openpak.org/api/v1/network/profile?platform=switch` в `/opt/zapret2/ipset/zapret-hosts-user.txt`. Для автообновления каждые 6 часов — `zapret2/openpak-hostlist.service` и `zapret2/openpak-hostlist.timer`. Готовая копия того же списка для ручной установки (её использует установщик Keenetic) — [`openpak-hosts.txt`](openpak-hosts.txt).
4. Поставьте systemd-юнит из `/opt/zapret2/init.d/systemd/zapret2.service` и включите:
   `systemctl enable --now zapret2`.
5. Включите шлюз для Switch: скрипт [`systemd/openpak-gateway-nat.sh`](systemd/openpak-gateway-nat.sh) и юнит [`systemd/openpak-gateway-nat.service`](systemd/openpak-gateway-nat.service). Он включает `ip_forward`, разрешает `FORWARD` и `MASQUERADE` только для `SWITCH_IP` (по умолчанию `192.168.10.214`), а DNS-запросы Switch (UDP/TCP 53, включая `8.8.8.8`) перенаправляет на dnsmasq шлюза `192.168.10.42:53`:

   ```sh
   cp systemd/openpak-gateway-nat.sh /usr/local/sbin/openpak-gateway-nat.sh
   chmod +x /usr/local/sbin/openpak-gateway-nat.sh
   cp systemd/openpak-gateway-nat.service /etc/systemd/system/
   systemctl daemon-reload
   systemctl enable --now openpak-gateway-nat
   ```

6. Отключите старые туннели и сервисы (их можно вернуть позже):

   ```sh
   systemctl disable --now awg-quick@awg0 xray openpak-routing \
     xray-subs-update.timer xray-subs-test.timer awg-panel xray-panel 2>/dev/null || true
   ```

   В `ip rule show`, `iptables -t nat -S` и `nft list ruleset` не должно остаться правил, заворачивающих трафик Switch в `awg0`/прокси.

Проверка: `pgrep -af nfqws2` — процесс с правилами TCP/443 и UDP/443 для OpenPak; `nft list table inet zapret2` — очереди TCP/443 и UDP `{443,10025,10125}`; `curl https://openpak.org/` отдаёт ~19 КБ за доли секунды. На Switch шлюз — `192.168.10.42`, NAT после проверки сети — B или C. Подробнее — в [`zapret2/README.md`](zapret2/README.md).

### OpenWrt / GL.iNet

Если провайдер не блокирует UDP до серверов OpenPak (`145.241.199.19`, `145.241.228.207`, порты `10025`/`10125`), туннель не нужен. Весь трафик Switch идёт напрямую (NAT будет B/C, а не D), а DPI на TCP/443 обходится официальным `zapret2` v1.0.9 — тем же способом, что описан в [`zapret2/README.md`](zapret2/README.md).

1. Установите `zapret2` в `/opt/zapret2`. Готовых пакетов в фидах OpenWrt нет: соберите `nfqws2`, `mdig`, `ip2net` из SDK по `docs/compile/build_howto_openwrt.txt` из репозитория `zapret2` (результат — ipk/apk и бинарники в `/opt/zapret2/binaries/my`) либо возьмите `zapret2-v1.0.9.tar.gz` и бинарники под архитектуру роутера.
2. Штатный init-скрипт OpenWrt лежит в `zapret2`: `init.d/openwrt/zapret2` → `/etc/init.d/zapret2`, `init.d/openwrt/90-zapret2` → `/etc/hotplug.d/iface/90-zapret2`.
3. Возьмите `zapret2/zapret2-openpak.conf`, замените `IFACE_WAN=enp3s0` на имя WAN-устройства роутера (`ip route show default`) и допишите файл в конец `/opt/zapret2/config`.
4. Заполните `/opt/zapret2/ipset/zapret-hosts-user.txt` списком хостов OpenPak (как в [`zapret2/README.md`](zapret2/README.md); готовый список можно скопировать с Debian-шлюза или обновлять по cron скриптом `zapret2/update-openpak-hostlist.sh`). `openpak-hostlist.service`/`.timer` — только для systemd.
5. Отключите туннельную схему: `awg-quick down awg0` (или `wg-quick down wg0`), `/etc/init.d/openpak-routing disable`; flow offloading в фаерволе должен быть выключен.
6. Выполните `chmod +x /etc/init.d/zapret2 /etc/hotplug.d/iface/90-zapret2 && /etc/init.d/zapret2 enable && /etc/init.d/zapret2 start`, затем проверьте `pgrep -af nfqws2` и `nft list table inet zapret2` — в правилах только TCP/443 и UDP `{443,10025,10125}`, без desync-правил для `nncs`.

### Keenetic + Entware

На Keenetic прямой маршрут с `zapret2` тоже работает. Установщик [`keenetic/install-openpak-zapret2.sh`](keenetic/install-openpak-zapret2.sh) сам скачивает свежий релиз сборки [necronicle/zapret2-z2k](https://github.com/necronicle/zapret2-z2k) (официальный `zapret2` v1.0.9 с исправлениями под Keenetic; в официальном Entware пакета нет), распаковывает его в `/opt/zapret2`, настраивает iptables + NFQUEUE только на TCP/443 и ставит hostlist OpenPak из [`openpak-hosts.txt`](openpak-hosts.txt). В нашем репозитории скомпилированных бинарников нет — только скрипт установки.

Что нужно на Keenetic:

- Entware на USB-накопителе (меню Keenetic → «Приложения» / OPKG) и SSH под root;
- включённый компонент **«Модули ядра подсистемы Netfilter»** в веб-интерфейсе («Изменить набор компонентов»). Без него `nfqws2` не запустится. На части прошивок этот пункт появляется только после выбора «Протокол IPv6».

Установка (в SSH-консоли роутера):

```sh
/opt/bin/opkg update && /opt/bin/opkg install curl ca-bundle
/opt/bin/curl -fsSL https://raw.githubusercontent.com/zkvich/openpak-switch-routing/main/keenetic/install-openpak-zapret2.sh | sh
```

Если `raw.githubusercontent.com` с роутера не открывается, используйте зеркало `https://cdn.jsdelivr.net/gh/zkvich/openpak-switch-routing@main/keenetic/install-openpak-zapret2.sh` или закрепите адрес: `/opt/bin/curl --resolve raw.githubusercontent.com:443:109.120.146.246 -fsSL https://raw.githubusercontent.com/zkvich/openpak-switch-routing/main/keenetic/install-openpak-zapret2.sh | sh`.

Установщик спросит, включить ли ежедневное обновление hostlist. Для неинтерактивного запуска задайте `HOSTLIST_UPDATE=1` (включить) или `HOSTLIST_UPDATE=0` (выключить) перед `sh`:

```sh
/opt/bin/curl -fsSL https://raw.githubusercontent.com/zkvich/openpak-switch-routing/main/keenetic/install-openpak-zapret2.sh | HOSTLIST_UPDATE=0 sh
```

Что делает установщик:

1. Доустанавливает из Entware: `ca-bundle libcurl curl coreutils-sort grep gzip tar ipset iptables xtables-addons_legacy kmod_ndms openssl-util`, а для ежедневного обновления — `cron`.
2. Узнаёт последний релиз `necronicle/zapret2-z2k` (GitHub API `releases/latest`, запасной путь — `releases.atom`), скачивает `zapret2-<тег>-openwrt-embedded.tar.gz` с готовыми бинарниками под все архитектуры Keenetic и выбирает нужные `nfqws2`/`mdig`/`ip2net` штатным `install_bin.sh`.
3. Копирует движок в `/opt/zapret2` и пишет `/opt/zapret2/config` на основе `config.default` с настройками: `FWTYPE=iptables`, `MODE_FILTER=hostlist`, `NFQWS2_PORTS_TCP=443`, `NFQWS2_PORTS_UDP=`, `DISABLE_IPV6=1`, `FLOWOFFLOAD=donttouch`, `WS_USER=nobody`, `NFQWS2_OPT="--bind-fix4 --bind-fix6 --ipcache-hostname=1 --filter-tcp=443 --filter-l7=tls <HOSTLIST> --payload=tls_client_hello --lua-desync=fake:blob=fake_default_tls:tcp_md5:repeats=1"`.
4. Кладёт hostlist из `openpak-hosts.txt` в `/opt/zapret2/ipset/zapret-hosts-user.txt`.
5. Ставит службу `/opt/etc/init.d/S99zapret2` (перед запуском подгружает модули ядра Netfilter — `xt_NFQUEUE`, `xt_connbytes`, `xt_multiport`, `xt_CONNMARK`, `xt_connmark`, `ip_set_*` — через `insmod`, потому что на Keenetic нет рабочего автозагрузчика модулей), хук NDM `/opt/etc/ndm/netfilter.d/000-zapret2.sh` (возвращает правила NFQUEUE, когда Keenetic пересобирает iptables при переподключении WAN или смене настроек) и скрипт обновления `/opt/sbin/openpak-hostlist-update`.
6. Если обновление включено, добавляет в `/opt/etc/crontab` строку `17 4 * * * root /opt/sbin/openpak-hostlist-update >/dev/null 2>&1` и запускает cron.

Повторный запуск установщика обновляет движок до последнего релиза и перезаписывает `config` и hostlist (строку cron не дублирует).

**Hostlist и свои хосты.** Список хостов лежит в репозитории: [`openpak-hosts.txt`](openpak-hosts.txt), одно имя на строку. Он собран из живого профиля OpenPak (`redirect.suffixes`, `redirect.exact`, ключи `redirect.overrides`) плюс диагностические имена. Чтобы добавить хосты, допишите их в `openpak-hosts.txt` и закоммитьте в `main` — Keenetic подтянет их при следующем ежедневном обновлении, а на шлюзе `zapret2/update-openpak-hostlist.sh` подхватит их автоматически (он читает профиль OpenPak). Запись `example.com` покрывает и все поддомены (`*.example.com`); для точечного хоста укажите полное имя. Обновить список на роутере сразу: `/opt/sbin/openpak-hostlist-update` (перезапускает службу, только если список изменился; `--no-restart` — без перезапуска). Скрипт качает список с `raw.githubusercontent.com`, при недоступности — с `cdn.jsdelivr.net`, затем с raw по закреплённому IP, и принимает только непустой файл с `openpak.org`. Включить или выключить ежедневный cron без переустановки: повторный запуск установщика с `HOSTLIST_UPDATE=1` или `HOSTLIST_UPDATE=0`.

Пересобрать `openpak-hosts.txt` из живых данных OpenPak: `python3 tools/update-openpak-hosts.py` (или с `--check`, чтобы только проверить актуальность). Скрипт повторяет логику Switch Patcher: берёт `https://openpak.org/api/v1/network/ceiling` и `.../profile?platform=switch`, оставляет только имена внутри разрешённых семейств ceiling, разворачивает `suffixes` в покрывающие суффиксы и добавляет `exact`/`overrides`; `never`-имена не попадают в список.

Проверка на роутере:

```sh
/opt/etc/init.d/S99zapret2 status          # zapret2: running (pid ...), NFQUEUE rules: 3, hostlist: ... (N hosts)
iptables -w -t mangle -S | grep NFQUEUE    # только -p tcp ... zport_tcp, UDP нет
pgrep -af nfqws2                           # --filter-tcp=443 ... --filter-l7=tls --hostlist=...
/opt/bin/curl -sS -m 15 -o /dev/null -w '%{http_code} %{size_download} bytes %{time_total}s\n' https://openpak.org/
```

Ожидается: служба запущена, в mangle три правила `NFQUEUE` (исходящие в `POSTROUTING`, входящие в `INPUT` и `FORWARD`) и ни одного UDP-правила, `openpak.org` отдаёт 200 и ~19 КБ за доли секунды. На Switch шлюз — `192.168.10.42`, после проверки сети NAT — B или C.

**Если не работает (Keenetic):**

- **`WARNING: kernel module ... is not available` или `nfqws2` не стартует** — не включён компонент «Модули ядра подсистемы Netfilter». Включите его (при необходимости сначала «Протокол IPv6»), перезагрузите роутер и выполните `/opt/etc/init.d/S99zapret2 restart`. Проверка: `lsmod | grep -E 'nfqueue|ip_set|xt_'` и `grep -E 'NFQUEUE|connbytes|multiport|CONNMARK' /proc/net/ip_tables_targets /proc/net/ip_tables_matches`.
- **`iptables: No chain/target/match`** при старте — модули не подгрузились или используется встроенный iptables Keenetic вместо `/opt/sbin/iptables`; проверьте `PATH` и вывод `/opt/etc/init.d/S99zapret2 start`.
- **`curl` из Entware не запускается (libcurl / `Illegal instruction`)** — `/opt/bin/opkg update && /opt/bin/opkg --force-reinstall install libcurl curl ca-bundle`.
- **После переподключения WAN пропали правила NFQUEUE** — хук не сработал или потерял права: `ls -l /opt/etc/ndm/netfilter.d/000-zapret2.sh`, затем `table=mangle type=iptables /opt/etc/ndm/netfilter.d/000-zapret2.sh` и через 3–5 с `iptables -w -t mangle -S | grep NFQUEUE`. Хук восстанавливает правила только при запущенном `nfqws2`.
- **Витрина пустая или зависает** — проверьте, что нужный домен есть в `/opt/zapret2/ipset/zapret-hosts-user.txt` (или покрыт суффиксом), обновите список `/opt/sbin/openpak-hostlist-update` и перезапустите `/opt/etc/init.d/S99zapret2 restart`.
- **NAT D** — в очереди оказался UDP или трафик заворачивается в другой туннель/политику Keenetic. В `iptables -w -t mangle -S` не должно быть UDP-правил; туннельные схемы с этого роутера надо снять.
- **Установщик отказывается ставиться** — на роутере уже стоит `z2k` или другой `/opt/etc/init.d/S99zapret2`. Удалите прежнюю установку, затем запустите установщик снова.

Полный набор **z2k** ([necronicle/z2k](https://github.com/necronicle/z2k)) с веб-панелью и автоподбором стратегий — альтернатива, если нужна панель управления; ставится по инструкции проекта и с нашим установщиком не совместим. Если UDP до серверов OpenPak провайдер режет — остаётся туннельный вариант Keenetic из раздела ниже. Если не хотите ставить что-либо на роутер — можно поставить отдельный Linux-шлюз (Debian) по [`zapret2/README.md`](zapret2/README.md).

---

## Туннельный вариант (AmneziaWG / WireGuard) — запасной вариант

Ниже — туннельная схема: через туннель идут только TCP и UDP к серверам OpenPak (`145.241.199.19`, `145.241.228.207`), весь остальной трафик (P2P игр, STUN, другие игры) — напрямую через провайдера. Она нужна, только если провайдер блокирует UDP до серверов OpenPak и прямой маршрут с `zapret2` не работает.

Туннель (особенно WARP/CGNAT) может давать NAT D. Ниже — исходные инструкции для OpenWrt, Keenetic и Linux-шлюза.

### Туннельный вариант: OpenWrt / GL.iNet

#### 1. Подключитесь к роутеру по SSH и определите интерфейсы

```sh
ssh root@192.168.1.1
ip -4 addr show br-lan
ip -4 route show default
```

Запомните:

- имя LAN-интерфейса (обычно `br-lan`);
- имя WAN-устройства из `ip route show default` (`eth0`, `eth1`, `pppoe-wan` и т.п.);
- IP-адрес Switch (например, `192.168.1.50`).

#### 2. Пакеты

```sh
opkg update
opkg install ip-full nftables
opkg install amneziawg-tools kmod-amneziawg 2>/dev/null || opkg install amneziawg-go
```

Для обычного WireGuard вместо AmneziaWG:

```sh
opkg install wireguard-tools kmod-wireguard
```

В новых версиях OpenWrt (`apk`) команды аналогичные. BusyBox-версия `ip` не подойдёт — нужен `ip-full`.

#### 3. Поднимите туннель

Создайте `/etc/amnezia/amneziawg/awg0.conf` (для WireGuard — `/etc/wireguard/wg0.conf` и замените `awg` на `wg`):

```ini
[Interface]
PrivateKey = ВАШ_ПРИВАТНЫЙ_КЛЮЧ
Address = 172.16.0.2/32
MTU = 1180
Table = off

[Peer]
PublicKey = ПУБЛИЧНЫЙ_КЛЮЧ_СЕРВЕРА
AllowedIPs = 0.0.0.0/0
Endpoint = АДРЕС_СЕРВЕРА:ПОРТ
PersistentKeepalive = 25
```

Обязательные параметры:

- `MTU = 1180` (для WAN MTU 1280) — иначе после инкапсуляции пакеты не пролезают в WAN;
- `Table = off` — туннель не должен прописывать маршрут по умолчанию в основную таблицу, маршрут для нужного трафика создаст скрипт;
- `AllowedIPs = 0.0.0.0/0` — чтобы через туннель можно было выпустить любой адрес.

Запуск и проверка:

```sh
awg-quick up awg0
ip link show awg0
awg show awg0
ping -c 2 -I awg0 1.1.1.1
```

`awg show awg0` должен показать ненулевой `latest handshake`, `ping` — проходить. Если туннель не поднимается, сначала добейтесь handshake (ключи, Endpoint, фаервол провайдера).

Чтобы туннель поднимался после перезагрузки, включите `awg-quick@awg0` (или добавьте `awg-quick up awg0` в `/etc/rc.local` до `exit 0`).

#### 4. Firewall

В LuCI: **Network → Firewall → Zones → wan → Edit**:

- в **Devices** добавьте `awg0` (или `wg0`);
- включите **Masquerading**;
- убедитесь, что **Forward** `lan → wan` разрешён (**Allow forward to destination zones: wan**).

В **Network → Firewall → General settings** отключите **Software flow offloading** и **Hardware flow offloading** — иначе часть соединений может обходить правила.

#### 5. Скопируйте файлы

С ПК (из папки репозитория):

```sh
scp openwrt/openpak-routing.sh openwrt/openpak-routing.conf openwrt/openpak-routing.init openwrt/99-openpak-routing root@192.168.1.1:/tmp/
```

На роутере:

```sh
mkdir -p /usr/share/openpak-routing
cp /tmp/openpak-routing.sh   /usr/share/openpak-routing/openpak-routing.sh
cp /tmp/openpak-routing.init /etc/init.d/openpak-routing
cp /tmp/openpak-routing.conf /etc/openpak-routing.conf
cp /tmp/99-openpak-routing   /etc/hotplug.d/iface/99-openpak-routing
chmod +x /usr/share/openpak-routing/openpak-routing.sh \
         /etc/init.d/openpak-routing \
         /etc/hotplug.d/iface/99-openpak-routing
```

#### 6. Настройте `/etc/openpak-routing.conf`

```ini
TUNNEL_IF="awg0"                              # имя туннеля из шага 3
WAN_IF="wan"                                  # можно оставить, скрипт сам найдёт устройство default-маршрута
LAN_IF="br-lan"                               # LAN-интерфейс из шага 1
SWITCH_IP="192.168.1.50"                      # IP Switch; пусто "" = всё LAN
LAN_NET=""                                    # пусто = определится из LAN_IF
OPENPAK_V4="IP_СЕРВЕРА_1 IP_СЕРВЕРА_2"         # актуальные адреса уже прописаны в конфиге; меняйте, только если OpenPak их сменил
TUNNEL_MTU=1180
MSS_TUNNEL=1140
MSS_DIRECT=""                                 # например 1240, если WAN MTU 1280; пусто = выкл
FWMARK=0x50
TABLE=51820
```

#### 7. Запуск и автозагрузка

```sh
/etc/init.d/openpak-routing enable
/etc/init.d/openpak-routing start
```

Hotplug-скрипт `99-openpak-routing` автоматически перезапускает правила при поднятии туннеля или WAN.

#### 8. Проверка на роутере

```sh
nft list table inet openpak_pbr
ip rule show | grep 0x50
ip route show table 51820
ip route get IP_ОПЕНПАК from 192.168.1.50 iif br-lan mark 0x50
ip route get IP_ОПЕНПАК from 192.168.1.50 iif br-lan mark 0
```

Ожидается:

- `nft` показывает таблицу `openpak_pbr` с цепочками `prerouting`, `forward_mss`, `postrouting`;
- есть правило `fwmark 0x50 lookup 51820`;
- в таблице `51820` — `default dev awg0`;
- с меткой `0x50` маршрут идёт в `awg0`, без метки — в WAN-устройство.

После открытия магазина на Switch счётчик правила `meta mark set 0x50` в `nft list table inet openpak_pbr` должен увеличиваться.

#### 9. Проверка на Switch

1. Шлюз Switch — этот роутер, DNS можно оставить прежний.
2. Откройте OpenPak eShop: витрина должна загрузиться.
3. Проверка сети Switch / онлайн-игра: NAT должен остаться B или A.

#### Если не работает (OpenWrt)

- **Витрина пустая / грузится ~16 КБ и висит** — MTU/MSS. Уменьшите `TUNNEL_MTU` до `1160` и `MSS_TUNNEL` до `1120` в конфиге, перезапустите туннель и `/etc/init.d/openpak-routing reload`. Убедитесь, что в `/etc/config/firewall` выключен flow offloading.
- **Счётчик mark = 0** — не совпадают `SWITCH_IP`, `LAN_IF` или трафик идёт мимо роутера. Проверьте `nft list table inet openpak_pbr` и IP Switch.
- **`ip: invalid argument` / нет `fwmark`** — установлен BusyBox `ip`; установите `ip-full` и перезапустите.
- **NAT D / не находит игроков** — в туннель ушёл весь UDP, а не только UDP к серверам OpenPak. В правиле должны быть адреса OpenPak (`ip daddr { ... }`) и `meta l4proto { tcp, udp }`; остальной UDP-трафик (P2P, STUN) не должен получать метку — проверьте `nft list table inet openpak_pbr` и маршрут с `mark 0` (должен быть через WAN).
- **NAT B и ошибка `2618-0513` («не удалось преобразовать тип NAT»)** — сначала проверьте, что UDP к серверам OpenPak (порты `10025`, `33334`, `33335`) идёт через туннель: при прямом пути ответы Pia-сервера не приходят, и P2P не поднимается. Если после этого ошибка остаётся у обоих игроков с NAT B, включите DMZ или проброс UDP на Switch хотя бы на одном из роутеров; также проверьте, что у Switch один NAT, а не двойной.
- **Правила пропали после перезапуска туннеля** — hotplug не сработал; выполните `/etc/init.d/openpak-routing reload` и проверьте `/etc/hotplug.d/iface/99-openpak-routing`.

---

### Туннельный вариант: Keenetic + Entware

Нужен USB-накопитель и установленный компонент Entware. Туннель поднимается либо штатным WireGuard-клиентом Keenetic, либо `wireguard-go` из Entware; маркировку, MSS и NAT делают `ip-full` и `iptables` из Entware.

#### 1. Установите Entware

1. Подключите к Keenetic USB-накопитель (рекомендуется ext4; можно отформатировать в веб-интерфейсе Keenetic или заранее на ПК).
2. В веб-интерфейсе Keenetic установите компонент **Entware** (раздел «Управление → Приложения» / «OPKG», название зависит от версии прошивки). Дождитесь установки — файлы появятся в `/opt` на накопителе.
3. Подключитесь по SSH:

   ```sh
   ssh root@192.168.1.1
   ```

   Пароль — пароль администратора Keenetic. Если SSH отключён, включите его в веб-интерфейсе.

4. Проверьте Entware:

   ```sh
   /opt/bin/opkg update
   ```

#### 2. Установите пакеты

```sh
/opt/bin/opkg update
/opt/bin/opkg install ip-full iptables
```

При необходимости диагностики: `/opt/bin/opkg install curl tcpdump`.

Проверьте, что бинарники на месте:

```sh
/opt/sbin/ip -V
/opt/sbin/iptables -V
```

#### 3. Поднимите туннель

##### Вариант A (рекомендуется): штатный WireGuard-клиент Keenetic

1. В веб-интерфейсе: **Другие подключения → WireGuard** (или «WireGuard VPN») → добавьте подключение из вашего конфига.
2. Если в настройках есть поле MTU — укажите `1180`.
3. **Не** делайте это подключение основным для выхода в интернет (не включайте «Использовать для выхода в интернет» / не поднимайте его выше провайдера в приоритетах).
4. Подключите туннель.
5. Определите имя интерфейса:

   ```sh
   /opt/sbin/ip link show | grep -iE 'wg|awg'
   ```

   Keenetic может назвать его иначе (`wg0`, `nwg0`, `Wireguard0` и т.п.) — берите точное имя из вывода.
6. Проверьте туннель (подставьте своё имя):

   ```sh
   /opt/sbin/ip link set dev wg0 mtu 1180
   ping -c 2 -I wg0 1.1.1.1
   ```

##### Вариант B: wireguard-go из Entware

Подходит, если штатный клиент не умеет нужное (например, требуется свой конфиг) и в системе есть TUN.

```sh
/opt/bin/opkg install wireguard-go wireguard-tools
mkdir -p /opt/etc/wireguard
```

Создайте `/opt/etc/wireguard/wg0.conf`:

```ini
[Interface]
PrivateKey = ВАШ_ПРИВАТНЫЙ_КЛЮЧ
Address = 172.16.0.2/32
MTU = 1180
Table = off

[Peer]
PublicKey = ПУБЛИЧНЫЙ_КЛЮЧ_СЕРВЕРА
AllowedIPs = 0.0.0.0/0
Endpoint = АДРЕС_СЕРВЕРА:ПОРТ
PersistentKeepalive = 25
```

Запуск и проверка:

```sh
export PATH=/opt/sbin:/opt/bin:$PATH
wg-quick up wg0
wg show
ping -c 2 -I wg0 1.1.1.1
```

Для автозапуска создайте `/opt/etc/init.d/S98wireguard`:

```sh
#!/bin/sh
PATH=/opt/sbin:/opt/bin:$PATH
case "$1" in
  start) wg-quick up wg0 ;;
  stop)  wg-quick down wg0 ;;
  restart) wg-quick down wg0; wg-quick up wg0 ;;
esac
```

и выполните `chmod +x /opt/etc/init.d/S98wireguard`.

> Пакета AmneziaWG в репозитории Entware нет. Если провайдер блокирует обычный WireGuard, используйте OpenWrt с `amneziawg-go` или вручную положите бинарник `amneziawg-go` в `/opt/sbin`.

#### 4. Скопируйте файлы

С ПК:

```sh
scp keenetic/openpak-routing.sh keenetic/openpak-routing.conf keenetic/S99openpak-routing root@192.168.1.1:/tmp/
```

На роутере:

```sh
cp /tmp/openpak-routing.sh    /opt/sbin/openpak-routing.sh
cp /tmp/openpak-routing.conf  /opt/etc/openpak-routing.conf
cp /tmp/S99openpak-routing    /opt/etc/init.d/S99openpak-routing
chmod +x /opt/sbin/openpak-routing.sh /opt/etc/init.d/S99openpak-routing
```

#### 5. Настройте `/opt/etc/openpak-routing.conf`

```ini
TUNNEL_IF="wg0"          # точное имя из ip link show (шаг 3)
LAN_IF="br0"             # LAN-мост Keenetic, обычно br0
SWITCH_IP=""             # IP Switch; пусто = всё LAN
LAN_NET="192.168.1.0/24" # ваша LAN-подсеть (проверьте: ip -4 addr show br0)
OPENPAK_V4="IP_СЕРВЕРА_1 IP_СЕРВЕРА_2"   # уже заполнено в конфиге
TUNNEL_MTU=1180
MSS_TUNNEL=1140
MSS_DIRECT=""            # например 1240, если WAN MTU 1280; пусто = выкл
FWMARK=0x50
TABLE=51820
PREF_TUNNEL=50
WAIT_SEC=120
```

Если Keenetic уже использует метку `0x50` или приоритет `50` в своих правилах (проверьте `/opt/sbin/ip rule show`), поменяйте `FWMARK` (например, на `0x5050`) и `PREF_TUNNEL` (например, на `60`).

#### 6. Запуск

```sh
/opt/etc/init.d/S99openpak-routing start
```

Скрипт ждёт появления интерфейса `TUNNEL_IF` до `WAIT_SEC` секунд, затем:

- ставит `MTU` на туннель;
- добавляет маршрут `default dev <туннель> table 51820` и правило `fwmark 0x50 lookup 51820`;
- создаёт цепочки `OPENPAK_MARK` (mangle), `OPENPAK_MSS` (mangle), `OPENPAK_MASQ` (nat).

#### 7. Проверка

```sh
/opt/sbin/ip rule show | grep 0x50
/opt/sbin/ip route show table 51820
/opt/sbin/iptables -t mangle -L OPENPAK_MARK -vn
/opt/sbin/iptables -t mangle -L OPENPAK_MSS -vn
/opt/sbin/iptables -t nat -L OPENPAK_MASQ -vn
/opt/sbin/ip route get IP_ОПЕНПАК from 192.168.1.50 mark 0x50
/opt/sbin/ip route get IP_ОПЕНПАК from 192.168.1.50
```

После открытия магазина на Switch счётчики в `OPENPAK_MARK` и `OPENPAK_MASQ` должны расти. Маршрут с меткой `0x50` — через туннель для TCP и UDP к серверам OpenPak, без метки — через WAN для P2P/STUN и остальных игр.

#### 8. Автозагрузка

`S99openpak-routing` запускается при старте Entware. Если туннель поднимается позже, увеличьте `WAIT_SEC`. Если Keenetic пересоздал туннель с другим именем/после переподключения — перезапустите:

```sh
/opt/etc/init.d/S99openpak-routing restart
```

#### Если не работает (Keenetic)

- **`TUNNEL_IF not found`** — неверное имя интерфейса: `/opt/sbin/ip link show`. Штатный WireGuard-клиент может называть интерфейс не `wg0`.
- **Витрина пустая / обрывается на ~16 КБ** — уменьшите `TUNNEL_MTU`/`MSS_TUNNEL` (1160/1120), перезапустите туннель и `/opt/etc/init.d/S99openpak-routing restart`.
- **Счётчики `OPENPAK_MARK` = 0** — проверьте `LAN_IF` (`br0`), `SWITCH_IP`, `LAN_NET` и что Switch действительно ходит через Keenetic.
- **Нет доступа в интернет после запуска** — туннель стал маршрутом по умолчанию. Скрипт не трогает main-таблицу, проверьте настройки подключения WireGuard в Keenetic (не использовать для выхода в интернет) и `ip route show default`.
- **NAT D в играх** — в туннель попал весь UDP. В `OPENPAK_MARK` должны быть только правила с `-d` на адреса OpenPak и `-p tcp`/`-p udp`; P2P-трафик к другим IP должен идти без метки. Удалите лишние правила или перезапустите скрипт.
- **NAT B и ошибка `2618-0513` («не удалось преобразовать тип NAT»)** — сначала проверьте, что UDP к серверам OpenPak (порты `10025`, `33334`, `33335`) попадает в `OPENPAK_MARK` и идёт через туннель. Если после этого ошибка остаётся у обоих игроков с NAT B, включите DMZ или проброс UDP на Switch хотя бы на одном из роутеров; также проверьте, что у Switch один NAT, а не двойной.
- **`iptables: No chain/target/match`** — не хватает модулей ядра под iptables; проверьте, что используется `/opt/sbin/iptables` из Entware, а не встроенный бинарник Keenetic.

---

### Туннельный вариант: Linux-шлюз (systemd)

Если Switch ходит через отдельный ПК/мини-ПК с Debian/Ubuntu. Для прямого маршрута без туннеля используйте [`zapret2/README.md`](zapret2/README.md).

1. Установите `nftables`, `iproute2` и поднимите туннель `awg0` с `MTU = 1180` (как в шаге 3 OpenWrt; `Table = off` не обязателен, но скрипт рассчитан на отдельную таблицу `51820`).
2. Скопируйте скрипт и сервис:

   ```sh
   cp systemd/openpak-routing.sh /usr/local/sbin/openpak-routing.sh
   chmod +x /usr/local/sbin/openpak-routing.sh
   cp systemd/openpak-routing.service /etc/systemd/system/openpak-routing.service
   ```

3. Поправьте переменные в начале `/usr/local/sbin/openpak-routing.sh`:

   ```sh
   TUNNEL_IF=awg0
   SWITCH_IP=192.168.10.214
   LAN_NET=192.168.10.0/24
   LAN_IF=enp3s0
   OPENPAK_V4="IP_СЕРВЕРА_1 IP_СЕРВЕРА_2"
   TUNNEL_MTU=1180
   MSS_TUNNEL=1140
   MSS_DIRECT=1240
   ```

   `LAN_IF` — интерфейс, в который смотрит Switch; `MSS_DIRECT=1240` нужен при WAN MTU 1280, иначе оставьте пустым. Приоритеты правил уже заданы: `PREF_BASE=40` (TCP к OpenPak), `PREF_UDP_BASE=42` (UDP к OpenPak), `PREF_DIRECT=45` (весь остальной трафик LAN напрямую) — они должны оставаться меньше авто-правил туннеля (`48/49`), иначе будет NAT D.

4. Запуск:

   ```sh
   systemctl daemon-reload
   systemctl enable --now openpak-routing.service
   ```

5. Проверка:

   ```sh
   ip rule show | grep -E 'ipproto (tcp|udp)|enp3s0 lookup main'
   ip route get IP_ОПЕНПАК from 192.168.10.214 iif enp3s0 ipproto tcp
   ip route get IP_ОПЕНПАК from 192.168.10.214 iif enp3s0 ipproto udp
   ip route get 1.1.1.1 from 192.168.10.214 iif enp3s0 ipproto udp
   nft list table ip openpak_pbr
   ```

   TCP и UDP к серверам OpenPak должны уходить в `awg0` (это нужно и для магазина, и для Pia-рукопожатия: ответы сервера на UDP `10025` приходят только через туннель). Игровой UDP к пирам и STUN-серверам (`1.1.1.1` и т.п.) должен идти в `enp3s0` (WAN) — без этого будет NAT D.

   Если шлюз и роутер подключены в один L2-сегмент (как в примере), скрипт не NAT-ит прямой трафик Switch — роутер NAT-ит его сам, без двойного NAT. После смены сетевых настроек проверьте, что на Switch NAT A или B, а не D. NAT D обычно значит, что игровой трафик попал в туннель: правила `PREF_BASE`/`PREF_UDP_BASE`/`PREF_DIRECT` (по умолчанию 40–45) должны иметь номер меньше авто-правил туннеля (`wg-quick`/`awg-quick` обычно ставят `lookup` около 48–49).

   Если `2618-0513` остаётся при NAT B у обоих игроков — проверьте, что UDP к серверам OpenPak идёт в `awg0` (см. выше), а P2P-пир доступен напрямую; при закрытом входящем UDP с обеих сторон поможет DMZ/проброс портов хотя бы на одном роутере.

---

## Удаление

Прямой маршрут (`zapret2`):

```sh
systemctl disable --now zapret2
rm -f /etc/systemd/system/zapret2.service
systemctl daemon-reload
# по желанию: rm -rf /opt/zapret2 /usr/local/sbin/update-openpak-hostlist.sh
```

Шлюз для Switch (`openpak-gateway-nat`):

```sh
systemctl disable --now openpak-gateway-nat
rm -f /usr/local/sbin/openpak-gateway-nat.sh /etc/systemd/system/openpak-gateway-nat.service
systemctl daemon-reload
```

OpenWrt (туннельный вариант):

```sh
/etc/init.d/openpak-routing stop
/etc/init.d/openpak-routing disable
rm -f /usr/share/openpak-routing/openpak-routing.sh /etc/init.d/openpak-routing \
      /etc/openpak-routing.conf /etc/hotplug.d/iface/99-openpak-routing
```

Keenetic + Entware (туннельный вариант):

```sh
/opt/etc/init.d/S99openpak-routing stop
rm -f /opt/sbin/openpak-routing.sh /opt/etc/openpak-routing.conf /opt/etc/init.d/S99openpak-routing
```

Keenetic + Entware (прямой маршрут, установщик `install-openpak-zapret2.sh`):

```sh
/opt/etc/init.d/S99zapret2 stop
rm -f /opt/etc/init.d/S99zapret2 /opt/etc/ndm/netfilter.d/000-zapret2.sh \
      /opt/sbin/openpak-hostlist-update
sed -i '/openpak-hostlist-update/d' /opt/etc/crontab
/opt/etc/init.d/S10cron restart 2>/dev/null || true
rm -rf /opt/zapret2
```

Linux (туннельный вариант):

```sh
systemctl disable --now openpak-routing.service
rm -f /usr/local/sbin/openpak-routing.sh /etc/systemd/system/openpak-routing.service
systemctl daemon-reload
```

## Файлы

```
openpak-switch-routing/
├── README.md
├── LICENSE
├── openpak-hosts.txt
├── tools/
│   └── update-openpak-hosts.py
├── zapret2/
│   ├── README.md
│   ├── zapret2-openpak.conf
│   ├── update-openpak-hostlist.sh
│   ├── openpak-hostlist.service
│   └── openpak-hostlist.timer
├── openwrt/
│   ├── openpak-routing.sh
│   ├── openpak-routing.init
│   ├── openpak-routing.conf
│   └── 99-openpak-routing
├── keenetic/
│   ├── install-openpak-zapret2.sh
│   ├── openpak-routing.sh
│   ├── openpak-routing.conf
│   └── S99openpak-routing
├── systemd/
│   ├── openpak-routing.sh
│   ├── openpak-routing.service
│   ├── openpak-gateway-nat.sh
│   └── openpak-gateway-nat.service
├── rustendo/
│   ├── README.md
│   ├── install-gateway.sh
│   ├── rustendo.env.example
│   ├── rustendo-net.sh
│   ├── rustendo-conntest.py
│   └── rustendo-*.service
├── diagnostics/
│   └── README.md
└── docs/
    └── WORKLOG.md
```
