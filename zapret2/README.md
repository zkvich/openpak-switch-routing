# Прямой маршрут + zapret2 (Debian, без туннеля)

Рекомендуемый вариант для **NAT type D** на Switch: не заворачивать консоль в туннель
(AmneziaWG/Xray/WARP), а оставить весь трафик Switch идущим напрямую через NAT роутера,
а зависание HTTPS OpenPak на ~14–16 КБ обойти на шлюзе официальным
[bol-van/zapret2](https://github.com/bol-van/zapret2) v1.0.9.

## Почему это работает

- DPI у провайдера режет TLS ClientHello к `openpak.org` и перенаправленным хостам
  OpenPak — HTTPS-ответы обрываются примерно на 14–16 КБ.
- Туннель/WARP лечит магазин, но заворачивает UDP и NAT-check, из-за чего Switch
  получает NAT D (или ломается P2P).
- `zapret2` отправляет фейковый ClientHello с TCP MD5 только для TCP/443 из hostlist.
  UDP (STUN, P2P, `nncs` 10025/10125) не перехватывается и идёт напрямую.
- Switch Patcher сам прописывает OpenPak-хосты в `/atmosphere/hosts/` на консоли,
  поэтому DNS-редирект на шлюзе не требуется.
- На проверенной сети ответы `nncs` на UDP 10025/10125 приходят и напрямую:
  внешний порт сохраняется и одинаков для всех серверов OpenPak.

## Требования

- Debian 12 как шлюз для Switch (в примерах интерфейс `enp3s0`, Switch `192.168.10.214`,
  шлюз `192.168.10.42`).
- Официальный `zapret2` v1.0.9 (не адаптер/форк).
- Туннели AmneziaWG/Xray/WARP и `openpak-routing` на шлюзе выключены.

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
Итоговый `NFQWS2_OPT` должен содержать только TCP/443 и `tls_client_hello`:

```
--filter-tcp=443 --filter-l7=tls <HOSTLIST> --payload=tls_client_hello --lua-desync=fake:blob=fake_default_tls:tcp_md5:repeats=1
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

### 5. Автообновление hostlist (по желанию)

```sh
cp openpak-hostlist.service openpak-hostlist.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now openpak-hostlist.timer
```

Таймер обновляет hostlist каждые 6 часов (`recheck_after` в профиле OpenPak).

### 6. Отключить старые туннели

```sh
systemctl disable --now awg-quick@awg0 xray openpak-routing \
  xray-subs-update.timer xray-subs-test.timer 2>/dev/null || true
```

Проверьте, что в `iptables -t nat -S`, `ip rule show` и `nft list ruleset`
не осталось правил, заворачивающих трафик Switch в `awg0`/прокси.

## Проверка

```sh
systemctl is-active zapret2
pgrep -af nfqws2
nft list table inet zapret2 | head -40

# В nft не должно быть UDP-очередей:
nft list table inet zapret2 | grep -i udp || echo "UDP not intercepted"

curl -4 -sS -m 12 -o /dev/null \
  -w 'openpak.org code=%{http_code} size=%{size_download} time=%{time_total}\n' \
  https://openpak.org/
curl -4 -sS -m 12 -o /dev/null \
  -w 'profile code=%{http_code} size=%{size_download}\n' \
  'https://openpak.org/api/v1/network/profile?platform=switch'
```

Ожидается: `openpak.org` отдаёт ~19 КБ без зависания, профиль — код 200,
`nfqws2` запущен только с `--filter-tcp=443`, UDP в nft не упоминается.

На Switch: шлюз `192.168.10.42`, без VPN/прокси; после проверки сети NAT должен быть
**B или C вместо D**, OpenPak и P2P работают.

## Другие платформы

- **OpenWrt 23.05+**: `zapret2` ставится из `/opt/zapret2` с init-скриптом `init.d/openwrt/zapret2` (бинарники под архитектуру роутера собираются через OpenWrt SDK по `docs/compile/build_howto_openwrt.txt` из репозитория `zapret2`; готового пакета в фидах нет). Пошагово — в разделе «Прямой маршрут без туннеля (zapret2)» корневого [`README.md`](../README.md).
- **Keenetic + Entware**: готовый установщик [`keenetic/install-openpak-zapret2.sh`](../keenetic/install-openpak-zapret2.sh) — скачивает свежий релиз сборки [necronicle/zapret2-z2k](https://github.com/necronicle/zapret2-z2k) (официальный `zapret2` v1.0.9 с исправлениями под Keenetic), ставит его в `/opt/zapret2`, настраивает iptables + NFQUEUE на TCP/443, hostlist из [`openpak-hosts.txt`](../openpak-hosts.txt) и по желанию ежедневное обновление hostlist через cron. Нужны Entware и компонент Keenetic «Модули ядра подсистемы Netfilter». Пошагово — в разделе Keenetic корневого [`README.md`](../README.md). Альтернатива с веб-панелью — полный набор [necronicle/z2k](https://github.com/necronicle/z2k) (с нашим установщиком не совместим), либо отдельный Debian-шлюз с `zapret2`, либо туннельная схема.

## Диагностика

- Если OpenPak снова зависает на ~14–16 КБ — проверьте, что hostlist содержит нужное имя
  (`update-openpak-hostlist.sh`) и `nfqws2` реально запущен с `--hostlist=...`.
- Если пропал интернет на других устройствах — убедитесь, что в nft-таблице `zapret2`
  только правила `tcp dport 443` / `tcp sport 443`, без UDP.
- Если провайдер блокирует UDP до `145.241.199.19`/`145.241.228.207` на `10025/10125`,
  прямой вариант не подойдёт — вернитесь к туннельной схеме из корневого README.
