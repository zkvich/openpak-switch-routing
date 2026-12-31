# OpenPak Switch Routing — полный журнал работы и передача контекста

Дата последнего обновления: 2026-12-28.

Этот README — единый список всего, что уже сделано, где лежат файлы, что проверено, что сломалось и как двигаться дальше. Предыдущая версия передачи контекста лежит в `HANDOFF.md`, этот файл её заменяет и дополняет.

---

## 1. Исходная цель

Настроить работу OpenPak на Nintendo Switch:

- обойти блокировку HTTPS/DPI со стороны провайдера;
- сохранить или улучшить NAT type (цель — не NAT D; NAT B/C допустим, NAT A требует отдельного публичного IP/VPS/full exit);
- не сломать UDP/STUN/P2P и NAT-проверки Nintendo;
- сделать документацию и установщики для Debian-шлюза, OpenWrt, Keenetic и альтернативы z2k;
- разобраться, как работает альтернативный полный набор `necronicle/z2k`, и что выбрать пользователю;
- разобраться с Raspberry Pi Zero в роли шлюза и схемой двойного шлюза.

Основной выбранный маршрут:

> **Прямой маршрут + официальный `zapret2` v1.0.9** без AmneziaWG/Xray/WARP: перехватывается только TCP/443 по hostlist OpenPak, UDP/STUN/P2P идут напрямую.

Туннельные схемы (AmneziaWG/WireGuard/WARP) оставлены как запасные/документированные.

---

## 2. Сеть и железо

- Шлюз: Debian 12, IP `192.168.10.42`.
- WAN/LAN-интерфейс шлюза: `enp3s0` (он же единственный физический LAN-интерфейс к роутеру `192.168.10.1`).
- Switch: `192.168.10.214` (по состоянию на последнюю проверку не отвечает и не виден в ARP).
- Внешний IP шлюза: `176.97.101.68`.
- Роутер: `192.168.10.1`.
- SSH к шлюзу: через локальный `rsh.py` (root/192.168.10.42, порт 22). Ранее `paramiko` не мог прочитать SSH banner, сейчас SSH снова работает.
- На шлюзе также установлен Docker с несколькими bridge-сетями; его правила влияли на `FORWARD` (политика `DROP`).

### Дополнительное железо из обсуждения

- Оригинальная Raspberry Pi Zero (ARMv6, без встроенного Wi-Fi/Bluetooth у пользователя) — скорее всего не подходит.
- Рекомендуемые варианты: Raspberry Pi Zero 2 W (ARMv7) или Raspberry Pi 3/4 + USB Ethernet.
- Подробнее про схему двойного шлюза и Pi Zero — в разделе 5.

---

## 3. Полная хронология: что делали

### 3.1. Инициализация репозитория и туннельная схема

Репозиторий: `https://github.com/zkvich/openpak-switch-routing.git`, ветка `main`.

Ранее были сделаны и запушены следующие коммиты:

| Коммит | Что сделано |
|---|---|
| `2749b30` | Fix policy rule priorities so game traffic stays direct (NAT B) |
| `0a12cfb` | Route OpenPak Pia UDP via tunnel, keep peer UDP direct |
| `58d8855` | Add direct zapret2 route for OpenPak HTTPS DPI |
| `f5231db` | Document direct zapret2 route for OpenWrt and Keenetic |
| `02a2dee` | Rewrite README: direct zapret2 route is now primary, tunnel is fallback |
| `3f5e3f5` | Keenetic: document direct zapret2 route via z2k installer |
| `db00d31` | Keenetic: add OpenPak zapret2 installer with optional daily hostlist update |
| `c7e1b4c` | Add OpenPak hostlist generator mirroring Switch Patcher ceiling rules |

Что было в ранней туннельной части:

- схема с AmneziaWG/Xray и policy routing;
- трафик OpenPak Pia UDP заворачивался в туннель, peer UDP шёл напрямую;
- исправляли приоритеты policy rules, чтобы игровой трафик оставался прямым и NAT был B;
- эти сервисы на шлюзе позже были остановлены и отключены из автозапуска, но их можно включить обратно;
- было выяснено, что туннель/WARP/CGNAT может сам давать NAT D, поэтому прямой путь предпочтительнее.

### 3.2. Прямой маршрут на Debian-шлюзе

- Установлен официальный `zapret2` v1.0.9 в `/opt/zapret2`.
- Используется конфигурация:

```text
NFQWS2_ENABLE=1
MODE_FILTER=hostlist
FWTYPE=nftables
POSTNAT=1
IFACE_WAN=enp3s0
NFQWS2_PORTS_TCP=443
NFQWS2_PORTS_UDP=
DISABLE_IPV6=1
FLOWOFFLOAD=donttouch
```

- Рабочая стратегия:

```text
--filter-tcp=443 --filter-l7=tls <HOSTLIST> \
--payload=tls_client_hello \
--lua-desync=fake:blob=fake_default_tls:tcp_md5:repeats=1
```

- `zapret2` активен (`systemctl is-active zapret2` → `active`), служба включена в автозапуск.
- AmneziaWG/Xray остановлены и отключены из автозапуска; политики, заворачивающие трафик в `awg0`/прокси, убраны.
- UDP не перехватывается: STUN, P2P и `nncs` на UDP 10025/10125 должны идти напрямую.
- DNS-редирект на шлюзе не обязателен: Switch Patcher v0.4.1+ сам прописывает OpenPak-хосты в `/atmosphere/hosts` на консоли.
- Проверялись HTTPS/DNS/UDP/STUN; `curl https://openpak.org/` отдаёт 200, профиль OpenPak отвечает.
- В `zapret2/update-openpak-hostlist.sh` — скрипт обновления hostlist на Debian-шлюзе из живого профиля OpenPak (без фильтрации по ceiling).
- В корне репозитория есть `zapret2/README.md` с инструкцией для Debian/прямого шлюза.
- Позже конфигурация расширена: UDP `443,10025,10125` и DNS DNAT для Switch (подробно в 3.10–3.11).

### 3.3. Keenetic-установщик

Файл: `openpak-switch-routing/keenetic/install-openpak-zapret2.sh` (~23 KB, POSIX sh).

Что делает установщик:

1. Проверяет/ставит зависимости Entware:
   `ca-bundle libcurl curl coreutils-sort grep gzip tar ipset iptables xtables-addons_legacy kmod_ndms openssl-util`, при ежедневном обновлении — `cron`.
2. Отказывается работать, если на роутере уже есть полный z2k:
   `/opt/etc/init.d/S99z2k-scheduler` или `/opt/zapret2/z2k-config-validator.sh`.
3. Находит последний релиз репозитория `necronicle/zapret2-z2k`:
   - GitHub API `releases/latest`;
   - запасной путь — `releases.atom`;
   - скачивает asset `zapret2-<tag>-openwrt-embedded.tar.gz`;
   - проверенный тег на момент тестов: `v1.0.9-z2k-r0`.
4. Распаковывает и запускает штатный `install_bin.sh`, копирует движок в `/opt/zapret2`.
5. Пишет `/opt/zapret2/config` на основе `config.default` с параметрами:
   - `FWTYPE=iptables`;
   - `MODE_FILTER=hostlist`;
   - `NFQWS2_PORTS_TCP=443`;
   - `NFQWS2_PORTS_UDP=`;
   - `DISABLE_IPV6=1`;
   - `FLOWOFFLOAD=donttouch`;
   - `WS_USER=nobody`;
   - `NFQWS2_OPT="--bind-fix4 --bind-fix6 --ipcache-hostname=1 --filter-tcp=443 --filter-l7=tls <HOSTLIST> --payload=tls_client_hello --lua-desync=fake:blob=fake_default_tls:tcp_md5:repeats=1"`.
6. Кладёт hostlist из `openpak-hosts.txt` в `/opt/zapret2/ipset/zapret-hosts-user.txt`.
7. Ставит `/opt/etc/init.d/S99zapret2`, который перед стартом подгружает модули ядра Netfilter:
   `xt_NFQUEUE`, `xt_connbytes`, `xt_multiport`, `xt_CONNMARK`, `xt_connmark`, `ip_set_*`.
8. Ставит NDM-хук `/opt/etc/ndm/netfilter.d/000-zapret2.sh`, который возвращает правила NFQUEUE при пересборке iptables Keenetic (переподключение WAN, смена настроек).
9. Ставит `/opt/sbin/openpak-hostlist-update`, который:
   - качает готовый `openpak-hosts.txt` из нашего репозитория с `raw.githubusercontent.com`;
   - при недоступности — с `cdn.jsdelivr.net`;
   - ещё fallback — raw по закреплённому IP;
   - принимает только непустой файл с `openpak.org`.
10. Если `HOSTLIST_UPDATE=1` (по умолчанию), добавляет cron:
    `17 4 * * * root /opt/sbin/openpak-hostlist-update >/dev/null 2>&1`
    и запускает cron. Строку не дублирует при повторном запуске.
11. Повторный запуск обновляет движок до последнего релиза, перезаписывает конфиг и hostlist.

Тестирование:

- установщик полностью прогонялся в WSL Debian с реальным релизом `v1.0.9-z2k-r0`;
- тестировался встроенный updater с реальным GitHub raw URL;
- **на реальном Keenetic установщик ещё не проверялся**.

Команда установки:

```sh
/opt/bin/opkg update && /opt/bin/opkg install curl ca-bundle
/opt/bin/curl -fsSL https://raw.githubusercontent.com/zkvich/openpak-switch-routing/main/keenetic/install-openpak-zapret2.sh | sh
```

Если `raw.githubusercontent.com` не открывается:

```sh
/opt/bin/curl -fsSL https://cdn.jsdelivr.net/gh/zkvich/openpak-switch-routing@main/keenetic/install-openpak-zapret2.sh | sh
```

или:

```sh
/opt/bin/curl --resolve raw.githubusercontent.com:443:109.120.146.246 -fsSL \
  https://raw.githubusercontent.com/zkvich/openpak-switch-routing/main/keenetic/install-openpak-zapret2.sh | sh
```

Управление hostlist на Keenetic:

- включить/выключить ежедневный cron:
  повторный запуск установщика с `HOSTLIST_UPDATE=1` или `HOSTLIST_UPDATE=0`;
- обновить список сразу: `/opt/sbin/openpak-hostlist-update`
  (`--no-restart` — без перезапуска службы);
- проверить:
  - `/opt/etc/init.d/S99zapret2 status`;
  - `iptables -w -t mangle -S | grep NFQUEUE`;
  - `pgrep -af nfqws2`;
  - `curl -sS -m 15 -o /dev/null -w '%{http_code} %{size_download} %{time_total}\n' https://openpak.org/`.

### 3.4. Генератор hostlist и `openpak-hosts.txt`

Файл: `openpak-switch-routing/tools/update-openpak-hosts.py` (stdlib Python 3).

Что выяснено и воспроизведено:

- OpenPak-сервер отдаёт live-профиль:
  `https://openpak.org/api/v1/network/profile?platform=switch`;
- также есть ceiling:
  `https://openpak.org/api/v1/network/ceiling`;
- генератор повторяет логику Switch Patcher:
  - `family_valid`, `hostname_valid`, `ipv4_valid`, `ceiling_covers`, `openpak_profile_policy` из `ceiling.c`;
  - `effective_rules` из `hosts.c`: suffixes как bare domain, exact, overrides, never не включается;
  - добавляет `openpak.org` первым и `savanna.srv.nintendo.net` последним.

Флаги:

```sh
python tools/update-openpak-hosts.py --out openpak-hosts.txt
python tools/update-openpak-hosts.py --check
```

- `--check` возвращает exit 1, если файл устарел.
- Запись выполняется атомарно, при неизменном результате файл не переписывается.
- Были проверки:
  - синтетический тест фильтрации по ceiling;
  - живая проверка `--check` → `up to date`;
  - raw URL файла в репозитории возвращает 200 с LF.

Текущий `openpak-hosts.txt`:

- 104 хоста;
- сформирован по live-профилю `generated_at=1798052241` (2026-12-23);
- ceiling v28 (issued 2026-12-23, 46 switch families, 76 ip_redirects);
- внутри: 19 suffixes, 82 exact, 1 override `nncs2-lp1.n.n.srv.nintendo.net`, 5 never исключены;
- первым идёт `openpak.org`, последним `savanna.srv.nintendo.net`.

Цепочка обновления:

```text
OpenPak API
  → tools/update-openpak-hosts.py
  → openpak-hosts.txt
  → Keenetic cron /opt/sbin/openpak-hostlist-update
```

Отдельно:

- Debian-скрипт `zapret2/update-openpak-hostlist.sh` обновляет hostlist прямо на шлюзе из profile API и не фильтрует по ceiling;
- Keenetic-обновлятор не генерирует список, а только скачивает готовый `openpak-hosts.txt`.

### 3.5. Анализ исходников OpenPak Switch Patcher

Клонирован публичный репозиторий `openpak/switch-patcher`:

- лицензия AGPL-3.0-only;
- версия v0.6.0;
- commit `5c81e22c08b6cad2cf4d86c976b8961fdcbb9bbd`;
- локальный путь:
  `C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\switch-patcher-src`.

Читали/анализировали:

- `source/ceiling.c`;
- `source/hosts.c`;
- `source/policy.c`;
- `source/netfetch.c`;
- `docs/protocol.md`;
- `tools/atmosphere-*.patch`.

Локальная папка `ishodniikod/` (пользовательские NSP, boot zip, lock json, распакованный boot package) остаётся в репозитории локально и игнорируется через `.gitignore`.

Что выяснено:

- OpenPak на Switch правит hosts через `dns_mitm`:
  `*.family` + apex, exact, overrides; `never` исключается;
- затем используются CA и SSL-патчи;
- в составе идут кастомный `package3-openpak` и пропатченные KIP, включая `bsd_mitm` с `ip_redirect`:
  - пример: `0100C6800B934000` → `145.241.199.19:22690`;
- NAT-проверка идёт на:
  - `nncs1` → `145.241.199.19`;
  - `nncs2` → `145.241.228.207`;
  - UDP 10025/10125.

Старый SD-дамп `C:\Users\Zaki Zakov\Documents\openpak`:

- патч v0.4.1;
- ceiling v20;
- profile `generated_at=1797634843` (2026-12-18), 101 правило;
- в `diagnostics.txt`:
  - NAT server DNS: Distinct addresses;
  - UDP 10025/10125 на обоих серверах;
  - External mapping: Stable in test.

Вывод по патчингу OpenPak:

- патчингом OpenPak нельзя починить HTTPS DPI и NAT D;
- единственный потенциально полезный патч — увеличить таймауты в `source/netfetch.c`:
  - сейчас connect 2 с, total 3 с;
  - в `network.log` Switch были таймауты загрузки profile/ceiling;
  - это потребует пересборки NSP через devkitPro, поэтому не делалось (опционально на будущее).

### 3.6. Исследование `necronicle/z2k`

Важно не путать:

- `necronicle/zapret2-z2k` — релизная сборка zapret2 v1.0.9 под Keenetic/OpenWrt, её ставит наш `keenetic/install-openpak-zapret2.sh`;
- `necronicle/z2k` — отдельный **полный набор z2k** с интерактивным меню, веб-панелью, WARP/Telegram и доп. функциями. Ставится из ветки `z2k-enhanced` своим установщиком. **С нашим установщиком несовместим.**

Клонирован репозиторий `necronicle/z2k`:

- локальный путь:
  `C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\z2k-repo`;
- последний коммит на момент клонирования:
  `acfdced495d6c4ac1d48fb7c6e810b65c27ef38e` (2026-12-23, p-89.16).

Локальные материалы:

- `C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\z2k\z2k-readme.md`;
- `z2k.sh` (2012 строк) — установщик/меню/CLI;
- `lib_install.sh` (~6087 строк) — интерактивный установщик;
- `files_S99zapret2.new`, `files_000-zapret2.sh`, `files_z2k-scheduler.sh`;
- распакованный релиз:
  `C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\z2k\extracted\zapret2-v1.0.9-z2k-r0\`.

Что известно про установку полного z2k:

Установка из ветки `z2k-enhanced`:

```sh
{ /opt/bin/curl --resolve raw.githubusercontent.com:443:109.120.146.246 -fsSL https://raw.githubusercontent.com/necronicle/z2k/z2k-enhanced/z2k.sh || /opt/bin/curl -fsSL https://raw.githubusercontent.com/necronicle/z2k/z2k-enhanced/z2k.sh; } | sh
```

Зависимости Entware:

```sh
opkg update && opkg install libcurl curl coreutils-sort grep gzip ipset iptables kmod_ndms xtables-addons_legacy openssl-util
```

Из README/исходников z2k:

- на всех прошивках Keenetic нужны «Модули ядра подсистемы Netfilter»;
- на старых прошивках также нужен «Протокол IPv6»;
- после установки выбрать в меню `[P]` → `[1]` для установки веб-панели;
- веб-панель: `http://ROUTER_IP:8088/`;
- по умолчанию панель без пароля и доверяет LAN; пароль задаётся через `[P]` → `[6]`;
- CLI: `z2k menu`; обновление — `[U]`; справка — `-h` / `[H]`;
- в меню есть `[W]` (WARP), `[T]` (Telegram), игровой режим и др. — для сценария «только OpenPak/Switch HTTPS» их лучше не включать;
- очистка: скрипт `z2k_cleanup.sh` из ветки `z2k-enhanced`;
- ежедневное обновление списков — 04:00, проверка 16KB — 03:30;
- точная внутренняя маршрутизация/таблицы policy routing z2k ещё не дочитаны до конца; для этого остались `ARCHITECTURE.md`, `docs/user-guide.md`, `docs/strategies.md`, `lib_install.sh`, `S99zapret2.new`.

### 3.7. Документация z2k и состояние репозитория

Создавались и переписывались файлы:

1. `openpak-switch-routing/z2k/README.md` — краткий README про z2k для Nintendo Switch.
2. `C:\Users\Zaki Zakov\Documents\Проект по умолчанию\HANDOFF.md` — первая версия полной передачи контекста.
3. `openpak-switch-routing/z2k/LINUX.md` — план/описание z2k на Linux-шлюзе и Raspberry Pi (появился позже, в текущем рабочем дереве тоже untracked).
4. Этот `README.md`.

Текущее содержимое `z2k/README.md` (по состоянию на последнее редактирование):

- заголовок «z2k для Nintendo Switch»;
- оглавление:
  1. Краткое описание;
  2. Техническая реализация;
  3. Установка и настройка;
  4. Особые нюансы;
- техническая часть:
  - NFQUEUE для TLS;
  - iptables/nftables + `MODE_FILTER=hostlist`;
  - настройки `NFQWS2_ENABLE=1`, `FWTYPE=nftables`, `POSTNAT=1`, `IFACE_WAN=enp3s0`;
  - поддержка full exit через VPS для NAT A;
- установка: `[P]` → `[1]`, избегать `[W]`/`[T]`, не использовать игровой режим, панель `:8088`, обновления `[U]`;
- особые нюансы: Pi Zero ARMv6 не подходит, Zero 2 W (ARMv7) или Pi 3/4; UDP/STUN не меняются; double NAT только для NAT B/C;
- в конце стоит ссылка на `README-troubleshooting.md`, но **этот файл ещё не создан** — ссылка битая.

Важно по git:

```
## main...origin/main
?? self-hosting/
?? z2k/
```

- последний запушенный коммит: `c7e1b4c`;
- `z2k/README.md` (и `z2k/LINUX.md`) **не закоммичены и не запушены**;
- `self-hosting/` тоже untracked (появилась не в рамках последних действий);
- корневой `README.md` репозитория уже упоминает z2k как альтернативу, но ссылки на `z2k/README.md` там нет;
- `HANDOFF.md` и этот корневой `README.md` лежат вне git-репозитория, в `C:\Users\Zaki Zakov\Documents\Проект по умолчанию`.

### 3.8. Схема двойного шлюза и Raspberry Pi

Разобрана схема из переписки пользователя (заков / собеседник):

```text
Интернет
  ↓
Основной роутер (NAT №1, DHCP, возможно изоляция клиентов)
  ↓ LAN или Wi-Fi-клиент
Raspberry Pi (forwarding, NAT №2, zapret2, DNS/DHCP/AP)
  ↓ Wi-Fi AP или USB Ethernet
Nintendo Switch
```

Выводы:

- На Switch вручную задаётся IP/маска и **шлюз = IP Raspberry**.
- Switch физически подключается к Raspberry, а не к основному роутеру, поэтому шлюзом является Raspberry.
- На Raspberry нужны:
  - `ip_forward=1`;
  - NAT/MASQUERADE на uplink;
  - DHCP/AP для Switch либо ручная настройка на Switch;
  - zapret2 на forward/postrouting (только TCP/443).
- На одной Wi-Fi-радиокарте обычно нельзя одновременно быть AP для Switch и клиентом основного Wi-Fi. Нужен вариант:
  - LAN-кабель к роутеру + Wi-Fi AP;
  - или Wi-Fi uplink + USB Ethernet;
  - или второй Wi-Fi адаптер.
- Это **двойной NAT**: Raspberry NAT + основной роутер NAT.
- Обычно даёт NAT B/C, не A; NAT A требует публичного IP/full-exit через VPS.
- Работе интернета/eShop/OpenPak double NAT обычно не мешает, но влияет на NAT type, P2P, голосовой чат и часть онлайн-функций.
- Изоляция клиентов на основном роутере не мешает Switch выходить в интернет через Raspberry, но мешает доступу к Raspberry по SSH/LAN с других устройств основной сети.
- DMZ на основном роутере не убирает двойной NAT, а только пробрасывает входящие на Raspberry.
- Оригинальная Raspberry Pi Zero (ARMv6, без встроенного Wi-Fi/Bluetooth у пользователя) скорее всего не подходит: нужно проверить ELF-архитектуру `binaries/linux-arm/nfqws2` в релизе z2k (ARMv6 vs ARMv7), плюс слабый CPU и нужен USB-адаптер. Zero 2 W (ARMv7) или Pi 3/4 с USB Ethernet — рекомендуемый вариант.
- Утверждение «double NAT не поддерживается» требует проверки по коду z2k; в нашей Linux-схеме double NAT — обычная маршрутизация.

### 3.9. Диагностика «нет интернета» на Switch 2026-12-25

После сообщения пользователя «нет интернета пишет» и «даже список друзей не грузит» были выполнены проверки и исправления.

#### Проверка шлюза до исправления

- SSH к `192.168.10.42` заработал.
- Шлюз в интернет ходит:
  - `ping 1.1.1.1` — OK;
  - `curl -I https://openpak.org/` — HTTP/2 200;
  - DNS `dnsmasq` активен, слушает `192.168.10.42:53`;
  - `zapret2` активен.
- Но в настройках шлюза обнаружено:
  - `net.ipv4.ip_forward = 1` уже был включён;
  - `FORWARD` policy был `DROP` (Docker), а правил ACCEPT для LAN/Switch не было;
  - в `nat POSTROUTING` были только MASQUERADE для Docker-подсетей `172.*`, правила для `192.168.10.214` не было.

#### Что исправлено на шлюзе

Добавлены правила:

```sh
iptables -w -I FORWARD 1 -s 192.168.10.214/32 -j ACCEPT
iptables -w -I FORWARD 1 -d 192.168.10.214/32 -j ACCEPT
iptables -w -t nat -A POSTROUTING -s 192.168.10.214/32 -o enp3s0 -j MASQUERADE
```

Создан постоянный скрипт `/usr/local/sbin/openpak-gateway-nat.sh` на шлюзе:

- команды `up`, `down`, `status`;
- переменные `SWITCH_IP=192.168.10.214`, `WAN_IF=enp3s0`;
- при `up`:
  - `sysctl -w net.ipv4.ip_forward=1`;
  - `sysctl -w net.ipv4.conf.all.send_redirects=0`;
  - `sysctl -w net.ipv4.conf.enp3s0.send_redirects=0`;
  - проверка/добавление правил FORWARD и MASQUERADE;
- при `down` — удаление этих правил.

Создан systemd unit `/etc/systemd/system/openpak-gateway-nat.service`:

```ini
[Unit]
Description=OpenPak gateway forwarding/NAT for Nintendo Switch
After=network-online.target docker.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
Environment=SWITCH_IP=192.168.10.214
Environment=WAN_IF=enp3s0
ExecStart=/usr/local/sbin/openpak-gateway-nat.sh up
ExecStop=/usr/local/sbin/openpak-gateway-nat.sh down

[Install]
WantedBy=multi-user.target
```

Служба включена и запущена:

- `systemctl is-enabled openpak-gateway-nat` → `enabled`;
- `systemctl is-active openpak-gateway-nat` → `active`.

Создан `/etc/sysctl.d/99-openpak-gateway.conf`:

```text
net.ipv4.ip_forward=1
net.ipv4.conf.all.send_redirects=0
net.ipv4.conf.enp3s0.send_redirects=0
```

Локальные копии исходников для загрузки:

- `C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\openpak-gateway-nat.sh`;
- `C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\openpak-gateway-nat.service`.

#### Проверка после исправления

- правила `FORWARD` и `MASQUERADE` для `.214` присутствуют;
- но счётчики этих правил — **0 пакетов**;
- `ping 192.168.10.214` со шлюза — 100% потерь;
- ARP-запись `192.168.10.214` — `INCOMPLETE`;
- в `conntrack` записей для `.214` нет;
- в `/var/log/dnsmasq.log` запросов от `.214` нет;
- был выполнен ping-sweep `192.168.10.2–254` со шлюза; среди живых хостов не найдено MAC-адресов Nintendo OUI;
- в логах DNS был только один LAN-клиент и сам `192.168.10.42`.

Вывод на тот момент: **трафик Switch вообще не доходит до `192.168.10.42`** — проблема не в NAT/zapret2, а в том, что Switch либо не в той сети/подсети, либо имеет другой IP, либо подключён через изоляцию/гостевую Wi-Fi сеть, либо не отвечает ARP.

Пользователю было предложено проверить на Switch:

- IP;
- маску;
- шлюз (должен быть `192.168.10.42` для схемы через шлюз);
- DNS (`192.168.10.42` или `1.1.1.1`);
- автоматические или ручные настройки;
- подключён ли Switch к той же Wi-Fi сети, что ПК/шлюз;
- нет ли изоляции клиентов/гостевой сети на роутере.

Дополнительно были временно использованы диагностические файлы:

- `%TEMP%\opencode\scan_lan.sh` (локальная копия) и `/tmp/scan_lan.sh` на шлюзе;
- `%TEMP%\z2k_diag.txt`, `%TEMP%\z2k_diag2.txt`, `%TEMP%\z2k_diag3.txt`, `%TEMP%\z2k_issue.txt`, `%TEMP%\z2k_scan.txt`, `%TEMP%\z2k_fix.txt`, `%TEMP%\z2k_nat_install.txt`, `%TEMP%\z2k_hist.txt` — локальные выгрузки вывода диагностики;
- на шлюзе `/tmp/scan_lan.sh` можно удалить после завершения диагностики.

### 3.10. UDP/QUIC и `nncs` в zapret2 (2026-12-28)

После того как Switch дошёл до OpenPak, проверялись UDP-порты `nncs` и QUIC.

- В `nfqws2` добавлены порты `NFQWS2_PORTS_UDP=443,10025,10125` и лимиты `NFQWS2_UDP_PKT_OUT=5`, `NFQWS2_UDP_PKT_IN=3`.
- В nft-таблице `inet zapret2` появились очереди: исходящие UDP `dport {443,10025,10125}` (первые 5 пакетов) и ответные `sport {443,10025,10125}` (первые 3 пакета).
- Правило для QUIC:
  `--filter-udp=443 --filter-l7=quic <HOSTLIST> --payload=quic_initial --lua-desync=fake:blob=fake_default_quic:repeats=6`.
- Для `nncs` (10025/10125) отдельных desync-правил нет: пакеты доходят до `nfqws2` и пропускаются без изменений. Вариант с `ipfrag`/desync пробовали — он ломал ответы UDP от серверов OpenPak (`145.241.199.19`, `145.241.228.207`), поэтому убран. Проба с шлюза: ответы на 10025/10125 приходят примерно за 70 мс.
- Проверка Switch: с консоли наблюдался только DNS-запрос на `8.8.8.8:53` (`atum.hac.lp1.d4c.nintendo.net`); `8.8.8.8:53` с шлюза не отвечает, `9.9.9.9:53` и `192.168.10.1:53` отвечают. Это и давало «нет интернета» при рабочем HTTPS.
- Скрипт применения overrides на шлюзе: `/tmp/apply_udp_overrides.py` (локальная копия `%TEMP%\opencode\apply_udp_overrides.py`) переписывает блок `# --- OpenPak overrides` в `/opt/zapret2/config`; затем `systemctl restart zapret2`.

### 3.11. DNS DNAT для Switch

В `/usr/local/sbin/openpak-gateway-nat.sh` (и в `systemd/openpak-gateway-nat.sh`) добавлены правила:

```sh
iptables -w -t nat -I PREROUTING 1 -s SWITCH/32 -p udp --dport 53 -j DNAT --to-destination 192.168.10.42:53
iptables -w -t nat -I PREROUTING 1 -s SWITCH/32 -p tcp --dport 53 -j DNAT --to-destination 192.168.10.42:53
```

- Переменные: `SWITCH_IP=192.168.10.214`, `WAN_IF=enp3s0`, `DNS_IP=192.168.10.42`.
- `down` снимает эти правила (циклами `while -C`), `status` показывает их.
- `systemd/openpak-gateway-nat.service` теперь задаёт `Environment=DNS_IP=192.168.10.42`.
- После обновления служба перезапущена: `openpak-gateway-nat` → `active`.
- Проверка: в `iptables -t nat -L PREROUTING -v -n` есть DNAT :53 для `192.168.10.214`. Счётчики `.214` на момент записи — 0: Switch после установки правил ещё не перепроверял сеть.

---

## 4. Текущее состояние на 2026-12-28

### Шлюз `192.168.10.42`

- SSH доступен через `rsh.py`.
- Интернет на шлюзе работает.
- `zapret2` активен: TCP/443 и UDP/443 по hostlist OpenPak, UDP `10025/10125` в очереди без desync.
- AmneziaWG/Xray отключены/остановлены.
- `openpak-gateway-nat.service` активен и включён в автозапуск; в unit заданы `SWITCH_IP=192.168.10.214`, `WAN_IF=enp3s0`, `DNS_IP=192.168.10.42`.
- IP forwarding, FORWARD ACCEPT, MASQUERADE и DNS DNAT (UDP/TCP 53 → `192.168.10.42:53`) настроены для `.214`.
- Switch `.214` снова в сети: 15+ ESTABLISHED-соединений к `145.241.199.19:443`, трафик идёт; DNAT-счётчики `.214` пока 0 — нужна повторная проверка сети на консоли.
- На шлюзе нет правила NAT для всей LAN-подсети `192.168.10.0/24`, только для `SWITCH_IP` (минимально).

### Репозиторий

- Последний запушенный коммит до этой сессии: `c7e1b4c`.
- `main` обновлён коммитом с NAT/DNS-скриптом, обновлённым конфигом zapret2, диагностикой и журналом; untracked остаются `self-hosting/`, `z2k/` (в `z2k/README.md` всё ещё битая ссылка на `README-troubleshooting.md`).
- В корне рабочей папки:
  - `HANDOFF.md` — прошлая версия;
  - `README.md` — копия этого журнала (вне git-репозитория).

### Switch

- IP `192.168.10.214`, шлюз `192.168.10.42`.
- HTTPS/OpenPak работает; для «нет интернета» добавлен DNS DNAT (Switch ходил на `8.8.8.8`).
- Нужна повторная проверка сети на Switch после установки DNAT: счётчики правила и записи в dnsmasq.log от `.214`.

---

## 5. Все файлы и пути

### В репозитории `openpak-switch-routing`

- `README.md` — основной README репозитория про маршруты, zapret2, OpenWrt, Keenetic, туннель.
- `openpak-hosts.txt` — 104 хоста, сгенерированный hostlist OpenPak.
- `keenetic/install-openpak-zapret2.sh` — Keenetic-установщик из `necronicle/zapret2-z2k` + NDM-хук + hostlist updater + cron.
- `keenetic/openpak-routing.sh` — скрипт туннельной/старой схемы.
- `zapret2/update-openpak-hostlist.sh` — обновление hostlist на Debian-шлюзе из profile API.
- `zapret2/README.md` — инструкция прямого маршрута на Debian.
- `zapret2/zapret2-openpak.conf` — overrides конфигурации zapret2.
- `zapret2/openpak-hostlist.service`, `zapret2/openpak-hostlist.timer` — автообновление hostlist на Debian (каждые 6 часов).
- `openwrt/` — материалы для OpenWrt/GL.iNet.
- `systemd/` — юниты/скрипты:
  - `openpak-routing.service`, `openpak-routing.sh` — ранняя туннельная схема;
  - `openpak-gateway-nat.sh`, `openpak-gateway-nat.service` — NAT/forwarding и DNS DNAT для Switch на Linux-шлюзе.
- `diagnostics/` — перенесённые диагностические скрипты, `rsh.py`, `rsh.example.py`, `scan_lan.sh` и `diagnostics/README.md` с описанием каждого файла.
- `docs/WORKLOG.md` — копия этого журнала внутри репозитория.
- `tools/update-openpak-hosts.py` — генератор `openpak-hosts.txt`, повторяющий ceiling/profile логику Switch Patcher.
- `z2k/README.md` — черновик README про z2k (untracked).
- `z2k/LINUX.md` — заметка про z2k на Linux/Raspberry (untracked).
- `self-hosting/` — untracked, содержимое не анализировалось в последней сессии.
- `ishodniikod/` — локальные пользовательские NSP/boot-материалы, игнорируется git.
- `.gitignore` — игнорирует `ishodniikod/`, `diagnostics/rsh.py` (пароль), `diagnostics/__pycache__/`, приватные конфиги/ключи.

### Вне репозитория (рабочая папка)

- `C:\Users\Zaki Zakov\Documents\Проект по умолчанию\README.md` — этот полный журнал.
- `C:\Users\Zaki Zakov\Documents\Проект по умолчанию\HANDOFF.md` — предыдущая версия handoff.
- `C:\Users\Zaki Zakov\Documents\Проект по умолчанию\rsh.py` — SSH-клиент к `192.168.10.42` (использует пароль из своих констант).
- `tmp_*.sh` — множество локальных диагностических/установочных скриптов прошлых сессий:
  - `tmp_final_network_check.sh`, `tmp_final_validation.sh`, `tmp_status_check.sh`;
  - `tmp_diag_*.sh`, `tmp_check_dns*.sh`, `tmp_fix_dns*.sh`;
  - `tmp_disable_awg_xray.sh`, `tmp_install_zapret*.sh`;
  - `tmp_reliability_and_src_test.sh`, `tmp_udp_after_zapret.sh`, `tmp_nncs_probe*.sh`;
  - `tmp_test_*.sh`, `tmp_validate_redirect_targets.sh`, `tmp_post_hostlist_test.sh` и др.
- `C:\Users\Zaki Zakov\Documents\openpak\` — старый SD-дамп Switch:
  `profile.json`, `ceiling.json`, `network.log`, `diagnostics.txt`, `reports.txt`.
- `zapret2-v1.0.9.tar.gz` — локальный архив релиза zapret2.

### Временные материалы OpenCode

- `C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\switch-patcher-src` — клон `openpak/switch-patcher`.
- `C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\z2k-repo` — клон `necronicle/z2k`.
- `C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\z2k\` — `z2k.sh`, `lib_install.sh`, `z2k-readme.md`, `files_S99zapret2.new`, `files_000-zapret2.sh`, `files_z2k-scheduler.sh`, `extracted\zapret2-v1.0.9-z2k-r0\`.
- `C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\openpak-gateway-nat.sh` и `.service` — копии установленных на шлюз файлов.
- `C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\scan_lan.sh` — скрипт ping-sweep LAN.

### На шлюзе `192.168.10.42`

- `/opt/zapret2/` — движок и конфиг zapret2.
- `/etc/systemd/system/zapret2.service` (или systemd-юнит из `/opt/zapret2/init.d/systemd/`) — служба zapret2.
- `/usr/local/sbin/openpak-gateway-nat.sh` — скрипт NAT/forwarding для Switch.
- `/etc/systemd/system/openpak-gateway-nat.service` — автозапуск скрипта.
- `/etc/sysctl.d/99-openpak-gateway.conf` — sysctl для forwarding/redirects.
- `/tmp/scan_lan.sh` — временный скрипт (можно удалить).

---

## 5.1. Подробное описание каждого файла

### 5.1.1. Репозиторий `openpak-switch-routing`

- **`.gitignore`** — исключает из git локальные исходники/бинарники `ishodniikod/`, приватные конфиги и ключи (`*.conf`, `*.key`, `*.pem`, `*cookie*`, `*.pcap`), но разрешает коммитить публичные примеры конфигов `openwrt/openpak-routing.conf`, `keenetic/openpak-routing.conf`, `zapret2/zapret2-openpak.conf`.

- **`LICENSE`** — лицензия MIT для нашего репозитория.

- **`README.md`** — основной пользовательский README проекта (не путать с этим журналом). Описывает:
  - прямой маршрут + `zapret2` как основной вариант;
  - туннельный вариант как запасной;
  - установку на Debian/Linux, OpenWrt/GL.iNet, Keenetic+Entware;
  - какие хосты входят в hostlist и как обновлять `openpak-hosts.txt`;
  - диагностику проблем на Keenetic и альтернативу z2k.

- **`openpak-hosts.txt`** — готовый hostlist OpenPak: 104 имени (по одному на строку), собранный из live-профиля и ceiling. Используется Keenetic-установщиком/обновлятором и может вручную копироваться в `/opt/zapret2/ipset/zapret-hosts-user.txt`.

- **`tools/update-openpak-hosts.py`** — Python-генератор `openpak-hosts.txt`. Загружает ceiling и profile OpenPak, применяет правила ceiling/hosts (как Switch Patcher), поддерживает `--out`, `--check`, `--ceiling-url`, `--profile-url`, пишет файл атомарно. Это «источник правды» для `openpak-hosts.txt`.

- **`keenetic/install-openpak-zapret2.sh`** — основной Keenetic-установщик прямого маршрута:
  - проверяет отсутствие full z2k;
  - ставит зависимости Entware;
  - скачивает последний релиз `necronicle/zapret2-z2k` (`zapret2-<tag>-openwrt-embedded.tar.gz`);
  - устанавливает движок в `/opt/zapret2`, пишет `config` с TCP/443 + hostlist;
  - ставит `/opt/etc/init.d/S99zapret2`, NDM-хук `/opt/etc/ndm/netfilter.d/000-zapret2.sh`;
  - ставит `/opt/sbin/openpak-hostlist-update` и опциональный cron на 04:17.

- **`keenetic/openpak-routing.sh`** — старый/запасной туннельный policy-routing скрипт для Keenetic+Entware: помечает trafic к OpenPak-серверам, заворачивает его в WireGuard/Entware-туннель, клэмпит MSS, делает MASQUERADE только в туннель. Для прямого маршрута не используется.

- **`keenetic/openpak-routing.conf`** — пример конфигурации для `keenetic/openpak-routing.sh`: `TUNNEL_IF`, `LAN_IF`, `SWITCH_IP`, `LAN_NET`, `OPENPAK_V4`, MTU/MSS, fwmark, table, priority.

- **`keenetic/S99openpak-routing`** — Entware init-скрипт для запуска/остановки/перезагрузки старого `openpak-routing.sh` на Keenetic.

- **`openwrt/openpak-routing.sh`** — туннельный policy-routing скрипт для OpenWrt (nftables/fw4): помечает TCP/UDP к OpenPak, направляет в таблицу туннеля, MSS clamp, остальной трафик — напрямую.

- **`openwrt/openpak-routing.conf`** — пример конфига для OpenWrt-скрипта (`awg0`, `wan`, `br-lan`, OpenPak IP и т.п.).

- **`openwrt/openpak-routing.init`** — init-скрипт OpenWrt (`/etc/init.d/openpak-routing`) для старого туннельного скрипта.

- **`openwrt/99-openpak-routing`** — hotplug-скрипт OpenWrt: при поднятии туннеля/WAN перезапускает/перечитывает правила `openpak-routing`.

- **`systemd/openpak-routing.service`** — systemd unit для старого туннельного `openpak-routing.sh` на Debian/Linux-шлюзе (oneshot, start/stop, после `network-online`, `wg-quick@awg0` и `awg-panel`).

- **`systemd/openpak-routing.sh`** — systemd-версия старого туннельного policy-routing скрипта для Linux-шлюза (в текущей рабочей схеме отключена/не используется, вместо неё zapret2).

- **`systemd/openpak-gateway-nat.sh`** — перенесённый в репозиторий скрипт NAT/forwarding и DNS для Switch (`up|down|status`): `FORWARD ACCEPT` и `MASQUERADE` на `WAN_IF` для `SWITCH_IP`, `ip_forward=1`, отключение send_redirects, DNAT UDP/TCP 53 Switch на `DNS_IP:53` (`192.168.10.42:53`). Все параметры переопределяются через окружение.

- **`systemd/openpak-gateway-nat.service`** — systemd unit автозапуска `openpak-gateway-nat.sh`; задаёт `SWITCH_IP=192.168.10.214`, `WAN_IF=enp3s0`, `DNS_IP=192.168.10.42`.

- **`diagnostics/`** — каталог диагностики:
  - `diagnostics/README.md` — описание каждого диагностического скрипта и примеры запуска;
  - `diagnostics/rsh.example.py` — публичный шаблон SSH-клиента (данные подключения через переменные окружения);
  - `diagnostics/rsh.py` — локальная рабочая копия с паролем шлюза (игнорируется git);
  - `diagnostics/scan_lan.sh` — ping-sweep LAN и ARP/neigh;
  - `diagnostics/tmp_*.sh`, `tmp_nncs_probe.py`, `tmp_zapret2_*` — перенесённые одноразовые диагностические/установочные скрипты (подробный список — в `diagnostics/README.md`);
  - `capture_warp.sh`, `install_paramiko.sh` — ранние вспомогательные скрипты.

- **`docs/WORKLOG.md`** — копия полного журнала из корня рабочей папки внутри репозитория (удобно отдавать вместе с репозиторием).

- **`zapret2/zapret2-openpak.conf`** — overrides-конфиг для `/opt/zapret2/config`: `FWTYPE=nftables`, `POSTNAT=1`, `IFACE_WAN=enp3s0`, `MODE_FILTER=hostlist`, `NFQWS2_PORTS_TCP=443`, `NFQWS2_PORTS_UDP=443,10025,10125`, `NFQWS2_UDP_PKT_OUT=5`, `NFQWS2_UDP_PKT_IN=3`, `DISABLE_IPV6=1`; два правила `nfqws2`: TCP/443 TLS fake/tcp_md5 и UDP/443 QUIC fake для `<HOSTLIST>` (OpenPak). Именно это вставляется в конец конфига zapret2 на Debian-шлюзе.

- **`zapret2/README.md`** — инструкция по прямому маршруту на Debian: установка zapret2 v1.0.9, конфиг, hostlist, systemd, проверка, диагностика.

- **`zapret2/update-openpak-hostlist.sh`** — Debian-обновлятор hostlist: скачивает live-профиль OpenPak и записывает `/opt/zapret2/ipset/zapret-hosts-user.txt` (без ceiling-фильтра, в отличие от Python-генератора). Поддерживает `--no-restart`.

- **`zapret2/openpak-hostlist.service`** — oneshot systemd-сервис, запускающий `update-openpak-hostlist.sh`.

- **`zapret2/openpak-hostlist.timer`** — systemd-таймер: обновление hostlist каждые 6 часов и через 2 минуты после загрузки.

- **`z2k/README.md`** — черновик краткого README про полный `necronicle/z2k`: что делает, техническая часть (NFQUEUE, hostlist, только TCP/443), установка/меню (`[P]`→`[1]`, избегать WARP/Telegram/игрового режима), нюансы (UDP не трогать, Pi Zero/ARM). Сейчас **не закоммичен**, ссылка на `README-troubleshooting.md` пока ведёт в никуда.

- **`z2k/LINUX.md`** — заметка/план использования z2k-подхода на обычном Linux-шлюзе и Raspberry Pi: WAN→Linux→LAN/AP→Switch, forwarding/NAT, только TCP/443 в NFQUEUE, ограничения double NAT и ARMv6. Тоже **не закоммичен**.

- **`self-hosting/README.md`** — README для самостоятельного развёртывания OpenPak-ядра (PostgreSQL, `account`, `website`, Caddy). Не входит в основную схему маршрутизации и пока **untracked**.

- **`self-hosting/install-core.sh`** — bootstrap-скрипт для Debian 12/Ubuntu: ставит Docker, клонирует `openpak/account` и `openpak/website`, генерирует секреты, поднимает Compose-стек минимального OpenPak-core. Тоже **untracked**.

### 5.1.2. Файлы на шлюзе `192.168.10.42`

- **`/opt/zapret2/`** — установленный `zapret2` v1.0.9: бинарники `nfqws2`, конфиг `/opt/zapret2/config`, hostlist `/opt/zapret2/ipset/zapret-hosts-user.txt` (OpenPak), init-скрипты и вспомогательные файлы. Бэкап конфига до overrides — `/opt/zapret2/config.openpak-tcp.bak`.

- **`/etc/systemd/system/zapret2.service`** (или systemd-unit из комплекта zapret2) — запускает `nfqws2` с параметрами из конфига; активен и включён.

- **`/usr/local/sbin/openpak-gateway-nat.sh`** — созданный нами скрипт «однорукого» шлюза для Switch:
  - `up`: включает `ip_forward`, отключает send_redirects, добавляет `FORWARD ACCEPT` и `MASQUERADE` на `enp3s0` для `.214`, а также DNAT UDP/TCP 53 этого адреса на `192.168.10.42:53`;
  - `down`: удаляет эти правила;
  - `status`: показывает правила для `.214`.
  - Поддерживает переопределение `SWITCH_IP`, `WAN_IF`, `DNS_IP` через окружение.

- **`/etc/systemd/system/openpak-gateway-nat.service`** — systemd unit для автозапуска `openpak-gateway-nat.sh up` при загрузке (After network-online/docker, oneshot, RemainAfterExit), с `Environment=SWITCH_IP`, `WAN_IF`, `DNS_IP`. Включён и активен.

- **`/etc/sysctl.d/99-openpak-gateway.conf`** — постоянные sysctl: `net.ipv4.ip_forward=1`, отключение `send_redirects` для all и `enp3s0`.

- **`/opt/etc/init.d/S99zapret2`, `/opt/etc/ndm/netfilter.d/000-zapret2.sh`, `/opt/sbin/openpak-hostlist-update`** — появятся на Keenetic после запуска `keenetic/install-openpak-zapret2.sh`; на Debian-шлюзе их нет (здесь используется systemd-вариант zapret2).

- **`/tmp/scan_lan.sh`** — временный скрипт ping-sweep LAN со шлюза; можно удалить.

### 5.1.3. Рабочая папка `C:\Users\Zaki Zakov\Documents\Проект по умолчанию`

- **`README.md`** — этот полный журнал работы и передачи контекста.

- **`HANDOFF.md`** — предыдущая версия полного handoff (от 2026-12-25, до добавления последних уточнений). Можно считать устаревшей копией.

- **`rsh.py`** — SSH-клиент к шлюзу `192.168.10.42` на Paramiko: команды `run`, `put`, `get`, `script`, `run_script`; пароль/учётка зашиты в константах файла.

- **`capture_warp.sh`** — старый вспомогательный скрипт для перехвата/диагностики WARP (из ранней туннельной части).

- **`install_paramiko.sh`** — вспомогательный скрипт установки Python-пакета Paramiko для работы `rsh.py`.

- **`zapret2-v1.0.9.tar.gz`** — локальный архив релиза zapret2, использовавшийся для установки/тестов.

- **`tmp_*.sh`** — одноразовые диагностические/установочные скрипты, запускавшиеся на шлюзе в разных сессиях. Основные:
  - **`tmp_install_zapret.sh`, `tmp_install_zapret_service.sh`** — установка/настройка zapret2 и systemd-службы;
  - **`tmp_disable_awg_xray.sh`** — остановка и снятие правил AmneziaWG/Xray;
  - **`tmp_check_dns*.sh`, `tmp_diag_dns*.sh`, `tmp_fix_dns*.sh`, `tmp_finish_dns_fix.sh`, `tmp_netinfo.sh`** — диагностика и починка DNS/dnsmasq;
  - **`tmp_udp_after_zapret.sh`, `tmp_nncs_probe*.sh`, `tmp_diag_nat.sh`, `tmp_test_other_ports.sh`** — проверки UDP/STUN/`nncs`/NAT и маршрутизации;
  - **`tmp_reliability_and_src_test.sh`, `tmp_final_network_check.sh`, `tmp_final_validation.sh`, `tmp_zapret_check.sh`, `tmp_zapret_validate.sh`** — проверки zapret2, OpenPak API, HTTPS, имитации источника `.252`;
  - **`tmp_post_hostlist_test.sh`, `tmp_test_all_hosts.sh`, `tmp_test_direct_urls.sh`, `tmp_validate_redirect_targets.sh`** — тесты hostlist и редиректов OpenPak;
  - **`tmp_diag_after_zapret.sh`, `tmp_status_check.sh`, `tmp_openpak_*.sh`, `tmp_run_blockcheck.sh`, `tmp_stop_blockcheck.sh`** — прочая диагностика состояния/OpenPak;
  - **`tmp_find_switch.sh`** — вспомогательный скрипт поиска/диагностики Switch в сети;
  - **`tmp_zapret2_hosts-user.txt`, `tmp_zapret2_overrides.conf`** — временные копии hostlist/конфига для тестов.

### 5.1.4. Временные исследовательские материалы

- **`C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\switch-patcher-src\`** — клон `openpak/switch-patcher` для анализа (`ceiling.c`, `hosts.c`, `policy.c`, `netfetch.c`, `docs/protocol.md`, `tools/atmosphere-*.patch`).

- **`C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\z2k-repo\`** — клон `necronicle/z2k` с `ARCHITECTURE.md`, `docs/user-guide.md`, `docs/strategies.md`, `z2k.sh`, `z2k_cleanup.sh` и др.

- **`C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\z2k\`** — выкачанные/распакованные материалы z2k:
  - `z2k-readme.md`, `z2k.sh`, `lib_install.sh`;
  - `files_S99zapret2.new`, `files_000-zapret2.sh`, `files_z2k-scheduler.sh`;
  - `extracted\zapret2-v1.0.9-z2k-r0\` (бинарники `linux-arm`, `linux-arm64`, `linux-mips` и др.).

- **`C:\Users\Zaki Zakov\Documents\openpak\`** — старый дамп SD-карты Switch:
  - `profile.json`, `ceiling.json` — старая версия профиля/ceiling;
  - `diagnostics.txt` — результаты NAT/UDP-проверок Switch;
  - `network.log`, `reports.txt` — сетевые логи и отчёты консоли.

- **`C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\openpak-gateway-nat.sh` и `.service`** — локальные копии установленных на шлюз файлов.

- **`C:\Users\Zaki Zakov\AppData\Local\Temp\opencode\scan_lan.sh`** — локальная копия скрипта ping-sweep LAN.

- **`%TEMP%\z2k_*.txt`** — локальные выгрузки вывода диагностики со шлюза (`z2k_diag*.txt`, `z2k_issue.txt`, `z2k_scan.txt`, `z2k_fix.txt`, `z2k_nat_install.txt`, `z2k_hist.txt`).

---

## 6. Что проверено, что не проверено

### Проверено

- `zapret2` v1.0.9 на Debian-шлюзе работает, HTTPS OpenPak идёт через NFQUEUE только по TCP/443.
- `zapret2` конфиг не перехватывает UDP.
- AmneziaWG/Xray не активны.
- Шлюз сам выходит в интернет, DNS работает.
- Keenetic-установщик и updater проходят в WSL с реальным релизом `v1.0.9-z2k-r0`.
- Генератор hostlist воспроизводит логику ceiling Switch Patcher и проходит `--check`.
- `openpak-hosts.txt` в репозитории актуален на момент проверки (live profile 2026-12-23, ceiling v28).
- На шлюзе добавлен и включён NAT/forwarding для `.214`.
- Проверено, что до исправления правила NAT/forwarding отсутствовали.

### Не проверено / открыто

- Keenetic-установщик **не запускался на реальном Keenetic**.
- Полный z2k **не устанавливался и не проверялся на реальном Keenetic**.
- z2k Linux-схема (из `LINUX.md`) пока только план, не реализована.
- Switch сейчас не выходит на `192.168.10.42`, причина не установлена: нужны настройки сети со Switch/проверка LAN.
- Архитектура `binaries/linux-arm/nfqws2` (ARMv6 vs ARMv7) не проверена `file`/`readelf`.
- Точная маршрутизация full z2k (`ARCHITECTURE.md`, `docs/user-guide.md`, `docs/strategies.md`, `S99zapret2.new`) не дочитана до конца.
- Патч `netfetch.c` в OpenPak не делался.
- `z2k/README.md` не закоммичен, ссылка на `README-troubleshooting.md` битая.
- `z2k/README.md` не слинкован из корневого README.
- `self-hosting/` не разобрана.

---

## 7. Как двигаться дальше

### Шаг 1. Починить интернет Switch

1. На Switch посмотреть: `Настройки → Интернет → Настройки подключения → (сеть) → Изменить параметры`.
2. Снять/записать:
   - IP-адрес;
   - маску;
   - шлюз;
   - DNS;
   - Automatic / Manual.
3. Проверить, что Switch в той же L2-сети `192.168.10.0/24`, что и шлюз/ПК, нет гостевой сети/AP isolation.
4. Если нужен шлюз `192.168.10.42`:
   - IP: свободный из `192.168.10.x` (например `.214`);
   - маска: `255.255.255.0`;
   - шлюз: `192.168.10.42`;
   - DNS: `192.168.10.42` или `1.1.1.1`.
5. Проверить на шлюзе:
   - `ping 192.168.10.214`;
   - `ip neigh show 192.168.10.214`;
   - `iptables -w -v -L FORWARD -n`;
   - `iptables -w -t nat -v -L POSTROUTING -n`;
   - `conntrack -L | grep 192.168.10.214`;
   - `tail -50 /var/log/dnsmasq.log`.
6. Если Switch не виден в сети — сначала решить вопрос L2/Wi-Fi/изоляции/подсети, а не NAT.

### Шаг 2. Доделать документацию z2k

1. Решить, что делать с `z2k/README.md`:
   - создать `z2k/README-troubleshooting.md` или убрать ссылку;
   - добавить ссылку на `z2k/README.md` из корневого `README.md`.
2. Проверить актуальность `z2k/LINUX.md`.
3. Закоммитить и запушить `z2k/` (после проверки, что `self-hosting/` не нужно).
4. При необходимости описать установленные на шлюз `openpak-gateway-nat.sh` и service в репозитории/README Debian-шлюза.

### Шаг 3. Проверить Keenetic

1. На реальном Keenetic включить Entware и компонент «Модули ядра подсистемы Netfilter» (при необходимости сначала «Протокол IPv6»).
2. Запустить `keenetic/install-openpak-zapret2.sh`.
3. Проверить:
   - `/opt/etc/init.d/S99zapret2 status`;
   - `iptables -w -t mangle -S | grep NFQUEUE`;
   - `pgrep -af nfqws2`;
   - `/opt/sbin/openpak-hostlist-update`;
   - доступность OpenPak с клиента.
4. Убедиться, что рядом не установлен full z2k.

### Шаг 4. Проверить z2k и Raspberry Pi (если нужно)

1. Проверить ELF-архитектуру бинарников релиза z2k (`readelf -h`/`file` для `linux-arm`) и совместимость с Pi Zero/Zero 2 W.
2. Дочитать `ARCHITECTURE.md`, `docs/user-guide.md`, `docs/strategies.md` из клона z2k, чтобы точно описать маршрутизацию и меню.
3. При реализации Linux-шлюза по `z2k/LINUX.md`:
   - использовать отдельные LAN/WAN интерфейсы (или одну физическую с Wi-Fi AP + uplink);
   - включить forwarding/MASQUERADE только для LAN-подсети;
   - NFQUEUE только TCP/443 + hostlist;
   - проверить сначала в Debian/WSL, затем на Raspberry.

### Шаг 5. Опционально

- Пропатчить таймауты `source/netfetch.c` в OpenPak (`connect` 2с / total 3с) и пересобрать NSP через devkitPro, если пользователь готов.
- Настроить автоматическое обновление `openpak-hosts.txt` по cron/CI (сейчас обновляется только Keenetic-путем после коммита в репозиторий; локально `tools/update-openpak-hosts.py --check`).
- Разобрать `self-hosting/`, если это часть проекта.

---

## 8. Полезные команды и доступы

### SSH к шлюзу

Из рабочей папки:

```powershell
python -X utf8 rsh.py run "..."
python -X utf8 rsh.py put "локальный_файл" /путь/на/шлюзе
python -X utf8 rsh.py get /путь/на/шлюзе "локальный_файл"
```

Если PowerShell ломает русский вывод — перенаправлять вывод в файл и читать его в UTF-8.

### Проверка zapret2 на шлюзе

```sh
systemctl is-active zapret2
pgrep -af nfqws2
nft list table inet zapret2 | head -60
curl -4 -sS -m 12 -o /dev/null -w '%{http_code} %{size_download} %{time_total}\n' https://openpak.org/
```

### Проверка шлюза/NAT для Switch

```sh
sysctl net.ipv4.ip_forward
iptables -w -v -L FORWARD -n
iptables -w -t nat -v -L POSTROUTING -n
ip neigh show 192.168.10.214
conntrack -L | grep 192.168.10.214
/usr/local/sbin/openpak-gateway-nat.sh status
systemctl status openpak-gateway-nat --no-pager
```

### Git

```powershell
$env:GIT_TERMINAL_PROMPT='0'
& "$env:TEMP\mingit\cmd\git.exe" -C "openpak-switch-routing" status --short --branch
& "$env:TEMP\mingit\cmd\git.exe" -C "openpak-switch-routing" log --oneline -8
& "$env:TEMP\mingit\cmd\git.exe" -C "openpak-switch-routing" add ...
& "$env:TEMP\mingit\cmd\git.exe" -C "openpak-switch-routing" commit -m "..."
& "$env:TEMP\mingit\cmd\git.exe" -C "openpak-switch-routing" push origin main
```

### Генератор hostlist

```sh
python tools/update-openpak-hosts.py --out openpak-hosts.txt
python tools/update-openpak-hosts.py --check
```

---

## 9. Краткое резюме для другой нейросети

- Проект уже прошёл путь от туннельной схемы AmneziaWG/Xray к прямому маршруту с официальным `zapret2` v1.0.9 на Debian-шлюзе и альтернативе z2k.
- Основная рабочая логика: только TCP/443 + hostlist OpenPak через NFQUEUE, UDP/STUN/P2P напрямую.
- В репозитории есть готовый Keenetic-установщик (не проверен на железе), генератор hostlist и 104-хостовый `openpak-hosts.txt`.
- На Debian-шлюзе `zapret2` активен, интернет есть; NAT/forwarding для Switch добавлен и включён в автозапуск, но Switch `.214` сейчас не виден в сети, поэтому трафик до шлюза не доходит.
- Первая задача сейчас — получить реальные настройки сети Switch и восстановить его доступ к `192.168.10.42`/интернету.
- Вторая — доделать/закоммитить `z2k/README.md`, создать troubleshooting или убрать битую ссылку, при необходимости описать `openpak-gateway-nat`.
- Третья — проверить Keenetic-инсталлятор на реальном устройстве и разобраться с z2k/Pi Zero, если это остаётся актуальным.

---

## 10. Self-hosted Rustendo на шлюзе (2026-12-29)

### Зачем

Официальный клиент Borealis (`borealis.nro`, режим Rustendo) проверки сервисов проходит (все
зелёные), но вход в аккаунт на официальном Rustendo заканчивался ошибкой Switch `2123-0011`.
Прямой доступ к `188.40.72.254`/`188.40.72.239` с консоли нестабилен, поэтому бэкенд Rustendo
поднят локально на шлюзе `192.168.10.42` из публичной сборки `Backend` (исходники лежат в
`openpak-switch-routing/Backend-main/Backend-main`, в git не коммитятся).

### Как устроено

- Borealis в hosts консоли прописывает `188.40.72.254` (основной: sni-router, NEX, nncs1,
  проверка соединения) и `188.40.72.239` (nncs2). Хосты на SD не менялись: шлюз сам делает DNAT
  трафика Switch (`192.168.10.214`) с этих адресов на локальные адреса `.43`/`.44`.
- На `enp3s0` добавлены адреса `192.168.10.43/32` (основной) и `192.168.10.44/32` (nat2), чтобы
  не конфликтовать с nginx на `192.168.10.42:80/443` и Docker kiwix на `:8080`.
- `rustendo all`: `sni-router` на `192.168.10.43:8443` (DNAT 443→8443), `dauth` 8001,
  `account` 8002, `scsi` 8003, `nncs` на `192.168.10.43:10025` и `.44:10025`. Страница аккаунта
  и `/internal/*` — `http://192.168.10.42:18080/`.
- ACNH: `nex-auth` на `127.0.0.1:60000` (через sni-router), `nex-secure` на `:60001`
  (`NEX_SECURE_URL` в тикете ведёт на `g2ee2e300-lp1.s.n.srv.nintendo.net:60001`), `datastore-api`
  на `127.0.0.1:8004`. Для ACNH в `rustendo.env` заданы `NEX_GAME=acnh`, `NEX_SECURE_KEY`,
  `NEX_ACCOUNT_URL=http://192.168.10.42:18080`, `NEX_SECURE_INTERNAL_URL=http://127.0.0.1:60081`,
  `NNCS_LISTEN=192.168.10.43:10025,192.168.10.44:10025`.
- Проверка соединения: `rustendo-conntest.py` на `:8088` отвечает `200` + `X-Organization:
  Nintendo` (DNAT 80→8088). Сертификаты: `scripts/dev-certs.sh` → `/opt/rustendo/data/certs`
  (Borealis отключает проверку CA патчами `exefs`/`nro_patches`, поэтому самоподписанный
  сертификат подходит).

### Сборка и установка на шлюзе

- Rust установлен в `/opt/cargo` + `/opt/rustup` (`minimal`, stable); исходники в
  `/opt/rustendo-src`; сборка `cargo build --release --locked` с `CARGO_BUILD_JOBS=2` (на 3.6 ГБ
  RAM, помог swap), бинарник 26 МБ в `/opt/rustendo/rustendo`, sha256
  `2fd7d30e0fdb7b96263dd5bba5ebee94aaaa909415de9ca0b3bb9e77f226523c`.
- Пользователь `rustendo` (system, nologin), данные в `/opt/rustendo/data` (SQLite
  `rustendo.db`, `signing_key.pem`, `certs/`), конфиг `/opt/rustendo/rustendo.env` (root:root
  600, ключи сгенерированы `openssl rand -hex 32`).
- Юниты: `rustendo-net` (адреса `.43`/`.44` + DNAT в `PREROUTING`, `RemainAfterExit`),
  `rustendo-conntest`, `rustendo-all`, `rustendo-nex-auth`, `rustendo-nex-secure`,
  `rustendo-datastore`; все включены в автозапуск.
- Важно: для прямых подключений к `.43` используется DNAT `--to-destination .43:8443/8088`, а не
  `REDIRECT` — `REDIRECT` подменяет адрес назначения на основной адрес интерфейса
  (`192.168.10.42`), где 80/443 заняты nginx.

### Проверено

- Все 6 юнитов `active`/`enabled`; порты слушают `.43:8443`, `.42:18080`, `127.0.0.1:8001-8004`,
  `127.0.0.1:60000`, `0.0.0.0:60001`, `0.0.0.0:8088`, UDP `.43/.44:10025`.
- С LAN-ПК: `http://192.168.10.43/` → `200` + `X-Organization: Nintendo`;
  `http://192.168.10.42:18080/` → `200` (форма входа/регистрации);
  SNI `accounts.nintendo.com` → `.43:443` → `200`; `api.hac.lp1.acbaa...` → `404` (ожидаемо,
  корень API); TLS-хендшейк к `.43:60001` с SNI `g2ee2e300-lp1...` — успешен; UDP-пробы nncs на
  `.43:10025` и `.44:10025` возвращают 16-байтные ответы с адресами серверов `.43`/`.44`.
- `nex-secure` после старта раз в 10 с успешно ходит в `/internal/blocks` на `:18080`.

### Что дальше

- Пользователю: открыть `http://192.168.10.42:18080/`, создать аккаунт Rustendo (логин 3–16,
  пароль 8+), на Switch в Borealis (режим Rustendo) выполнить привязку аккаунта Nintendo этим
  логином/паролем и проверить ACNH онлайн. При ошибке смотреть
  `journalctl -u rustendo-all -u rustendo-nex-auth -u rustendo-nex-secure -u rustendo-datastore -f`.
- В репозиторий добавлен каталог `rustendo/` (README, установщик, пример env, скрипты и юниты).

### 10.1. Привязка аккаунта и обновление бэкенда (2026-12-31)

- Привязка аккаунта на локальном Rustendo прошла успешно: `POST /register`, затем
  `authorize: signed in pid=1000000`, федерация BaaS (`device=3ed64364f5a674c1`), `PATCH .../links`.
  В `accounts.json` у `pid=1000000` теперь `baas_id=ad882a45810bf513`, устройство привязано.
  В `penne_links` появилась одна связка (консоль открывала Penne).
- После привязки в логах виден только запуск ACNH: `aauth` `application_auth_token` для
  `0100000000001014` и несколько `POST m-lp1.baas.nintendo.com/1.0.0/login` (17:44–17:49).
  Дальше запросов к `api.hac.lp1.acbaa...`, NEX auth/secure или друзьям не было; в `acnh/api.json`
  пусто (`users`, `lands`). Похоже на повторные попытки входа BaaS, но без консоли под рукой
  причину не подтвердить.
- Причина 502 на аватарах: публичная сборка не рендерит иконки (`base_url` пуст), прокси на
  `cdn-image-...baas.nintendo.com/1/...` отвечает 502 с предупреждением `website is not https`.
  Это известное ограничение публичной сборки, друзья видят стандартную иконку.
- Исходники на шлюзе обновлены с main `RustendoNetwork/Backend` (были от 2026-12-28, стали
  `1342217733` от 2026-12-30): исправлены `dauth /v8/challenge`, маршрут
  `bvc-hac-lp1.cdn.nintendo.net` → account, `dragons /v2/elicenses/revoke_all`, добавлены
  лимиты запросов, Penne binding, rich presence и синхронизация лобби. Сборка в
  `/opt/rustendo-next` (12 мин), бинарник `sha256 95600caee48d2e6ea3248c75239fc8bd7a3072c04aba703d76e2ad76f12f7865`.
  Перед установкой сервисы остановлены, база сохранена в
  `/opt/rustendo/backup/rustendo-20261231-pre-upgrade.db`, старый бинарник —
  `/opt/rustendo/rustendo.bak-20261231-*`. Все 6 юнитов снова `active`, проверки `200`.
- В `baas_login` добавлено локальное диагностическое логирование (не из upstream):
  `baas: login ok id=... pid=...` и `baas: login refused ... limited=false/true` — чтобы при
  следующем запуске ACNH точно увидеть, проходит ли вход и с каким id.
- Switch по состоянию на 2026-12-31 17:16 MSK выключен/не в сети (`ping` 100% потерь, ARP
  `INCOMPLETE`), поэтому живые проверки ACNH и друзей отложены до включения консоли.
- Официальные серверы Rustendo с шлюза сейчас доступны (`188.40.72.254`/`188.40.72.239`:
  `accounts.nintendo.com` и conntest отвечают `200`) — это запасной вариант, но по решению
  проекта Switch оставлен на локальном бэкенде.
- Для игры с другом из Беларуси нужно: убедиться, что WAN IP `176.97.101.68` не за CGNAT;
  пробросить на роутере `192.168.10.1` TCP 80/443/60001 и UDP 10025 на `192.168.10.42`;
  другу — hosts/Borealis на этот публичный IP и аккаунт на локальной странице; проверить NAT
  и P2P. Без доступа к роутеру проброс пока не настроен.
