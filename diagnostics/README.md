# Диагностика и помощники для шлюза

Каталог содержит скрипты, которыми пользовались при диагностике Debian-шлюза `192.168.10.42` и OpenPak/Switch: DNS, zapret2, UDP/STUN/NNCS, NAT, hostlist и т.п.

> Важно: большинство `tmp_*.sh` — одноразовые скрипты прошлых сессий с жёстко зашитыми путями (`/opt/zapret2`, `/etc/dnsmasq.d`, `enp3s0`, IP Switch и т.д.). Часть из них меняет конфигурацию (`tmp_apply_*`, `tmp_fix_*`, `tmp_install_*`, `tmp_disable_awg_xray.sh`). Перед запуском прочитайте скрипт и проверьте пути/IP под свою сеть.

## SSH и сеть

- `rsh.example.py` — шаблон SSH-клиента на Paramiko (команды `run`, `put`, `get`, `script`, `run_script`). Данные подключения берутся из переменных окружения: `OPENPAK_GATEWAY_HOST` (по умолчанию `192.168.10.42`), `OPENPAK_GATEWAY_PORT` (`22`), `OPENPAK_GATEWAY_USER` (`root`), `OPENPAK_GATEWAY_PASSWORD` (обязательна).
- `rsh.py` — локальная рабочая копия с зашитыми учётными данными шлюза. **Не коммитится в git** (добавлена в `.gitignore`), используйте `rsh.example.py` как публичный шаблон.
- `install_paramiko.sh` — установка `python3-paramiko` на Debian/Ubuntu: `apt-get update && apt-get install -y python3-paramiko`.
- `scan_lan.sh` — ping-sweep `192.168.10.2–254` и вывод ARP/neigh-таблицы; полезен, чтобы найти Switch/проверить L2-видимость. Запускать на шлюзе.
- `tmp_find_switch.sh` — расширенный поиск Switch: текущие соседи, ping-sweep, проверка доступных утилит (`arping`, `fping`, `nmap`, `arp-scan`).
- `capture_warp.sh` — tcpdump-захват трафика WARP/внешнего IP в `/root/warp_traffic.pcap` (остался от туннельной схемы).

## Установка/применение zapret2 и конфигурации

- `tmp_install_zapret.sh` — базовая установка zapret2 v1.0.9 в `/opt/zapret2`.
- `tmp_install_zapret_service.sh` — установка/включение systemd-службы zapret2.
- `tmp_apply_zapret_config.sh` — бэкап текущего `/opt/zapret2/config` в `config.orig`, восстановление из `config.orig` и дописывание `/tmp/zapret2_overrides.conf` (оверрайды из `tmp_zapret2_overrides.conf`).
- `tmp_zapret2_overrides.conf` — временный пример overrides-конфига для zapret2 (TCP/443, hostlist, TLS fake).
- `tmp_apply_full_hostlist.sh` — сборка/применение hostlist из сохранённого `/tmp/op_profile.json` (старый ручной способ до появления `tools/update-openpak-hosts.py`).
- `tmp_zapret2_hosts-user.txt` — маленький временный hostlist для тестов.
- `tmp_disable_awg_xray.sh` — остановка/отключение AmneziaWG и Xray, снятие правил policy routing/`MASQUERADE` для `awg0`.

## Проверка zapret2 и OpenPak

- `tmp_status_check.sh` — сводка состояния сервисов (`zapret2`, `awg-quick@awg0`, `xray`, `openpak-routing`, `dnsmasq`), интерфейсов и наличия Switch.
- `tmp_diag_after_zapret.sh` — диагностика после запуска zapret2: статус службы, nft/iptables, процессы, ping/ARP Switch, DNS.
- `tmp_final_network_check.sh` — финальная проверка сети: сервисы, интерфейсы, `ip rule`, маршруты, запросы к OpenPak API, проверка прямых TLS-соединений к `145.241.199.19`, conntrack Switch, NAT.
- `tmp_final_validation.sh` — расширенная финальная валидация сервисов, DNS, OpenPak и наличия Switch.
- `tmp_zapret_check.sh` — проверка таблицы `inet zapret2`, процесса `nfqws2` и доступности URL OpenPak.
- `tmp_zapret_validate.sh` — проверка `/etc/resolv.conf`, DNS-резолвинга и доступности OpenPak.
- `tmp_check_direct.sh` — проверка прямого внешнего IP и прямых TCP-подключений (без туннеля).
- `tmp_check_dns.sh` — инспекция конфигурации dnsmasq и DNS-запросов.
- `tmp_check_dns_redirect2.sh` — проверка логов dnsmasq по Nintendo/OpenPak/NNCS и клиентским IP.
- `tmp_check_resolv_perm.sh` — проверка `/etc/resolv.conf`: права, атрибуты, mount/findmnt.
- `tmp_diag_dns.sh` — диагностика DNS-резолверов и процессов (`dnsmasq`, `unbound`, `systemd-resolved` и т.п.).
- `tmp_diag_dns2.sh` — расширенная проверка `/run/dnsmasq/resolv.conf`, конфигов и юнита dnsmasq, замер DNS-запросов.
- `tmp_diag_dnsmasq_fail.sh` — диагностика падения/проверки конфигурации dnsmasq (`dnsmasq --test`, systemd-helper).
- `tmp_diag_nat.sh` — проверка `ip_forward`, `rp_filter`, conntrack UDP, правил `iptables FORWARD`.
- `tmp_finish_dns_fix.sh` — завершение починки DNS: перенос бэкапов dnsmasq из конфиг-каталога, проверка `dnsmasq --test`, рестарт и проверка резолвинга.
- `tmp_fix_dns_and_validate.sh` — правка `/etc/dnsmasq.d/local.conf` (с бэкапом), рестарт dnsmasq и валидация DNS.
- `tmp_find_dns_redirect.sh` — поиск DNS-редиректов/запросов Nintendo/OpenPak в логах dnsmasq.
- `tmp_netinfo.sh` — вывод сетевой информации и локального конфига dnsmasq.
- `tmp_openpak_check.sh` — проверка DNS/HTTP OpenPak, ответов profile API и ceiling API.
- `tmp_openpak_get_direct.sh` — прямой GET profile API в `/tmp/op_profile.json` и проверка `ca.pem`/корня OpenPak.
- `tmp_test_dns_upstreams.sh` — проверка разных DNS-upstream и их ответов.
- `tmp_test_direct_urls.sh` — проверка прямых URL OpenPak/перенаправленных хостов.
- `tmp_test_all_hosts.sh` — прогон всех хостов hostlist.
- `tmp_post_hostlist_test.sh` — проверка редиректнутых Nintendo/сторонних хостов через `145.241.199.19:443` после применения hostlist.
- `tmp_validate_redirect_targets.sh` — проверка редиректов через `145.241.199.19:443` при активном zapret2.
- `tmp_reliability_and_src_test.sh` — тест надёжности и работы запросов с исходного IP (добавляет временный `192.168.10.252` на интерфейс и bypass SNAT, затем убирает за собой).
- `tmp_test_other_ports.sh` — проверка прямого HTTP/других портов до OpenPak и серверов OpenPak (включая `145.241.199.19`).
- `tmp_udp_after_zapret.sh` — проверки UDP: STUN, `nncs` на 10025/10125, отсутствие UDP-правил в nft и имитация источника `192.168.10.252` без SNAT.
- `tmp_nncs_probe.py` — Python-проба `nncs`-UDP-серверов (порт/внешний mapping).
- `tmp_nncs_probe_unnat.sh` — запуск пробы `nncs` с временного IP без gateway SNAT.
- `tmp_run_blockcheck.sh` — запуск `blockcheck2.sh` из `/opt/zapret2` для домена `openpak.org` (TLS/HTTPS).
- `tmp_stop_blockcheck.sh` — остановка `blockcheck2.sh` и тестового `nfqws2`.

## Gateway NAT и DNS для Switch

Скрипт и systemd-юнит перенесены в `../systemd/`:

- `../systemd/openpak-gateway-nat.sh` — `up|down|status`: `FORWARD ACCEPT` и `MASQUERADE` только для `SWITCH_IP` (`192.168.10.214`) на `WAN_IF=enp3s0`, `ip_forward=1`, отключение send_redirects, а также DNAT UDP/TCP 53 Switch на `DNS_IP=192.168.10.42:53` (лечит недоступный `8.8.8.8`).
- `../systemd/openpak-gateway-nat.service` — автозапуск скрипта при загрузке (After network-online/docker), задаёт `SWITCH_IP`/`WAN_IF`/`DNS_IP`.

## Примеры использования

На Windows из каталога репозитория:

```powershell
$env:PYTHONIOENCODING = "utf-8"
python .\diagnostics\rsh.py run "systemctl is-active zapret2; iptables -w -t nat -S POSTROUTING | grep 192.168.10.214"
python .\diagnostics\rsh.py put .\diagnostics\scan_lan.sh /tmp/scan_lan.sh
python .\diagnostics\rsh.py run "bash /tmp/scan_lan.sh"
```

Для публичного шаблона `rsh.example.py` сначала задайте:

```powershell
$env:OPENPAK_GATEWAY_HOST = "192.168.10.42"
$env:OPENPAK_GATEWAY_USER = "root"
$env:OPENPAK_GATEWAY_PASSWORD = "..."
python .\diagnostics\rsh.example.py run "uptime"
```
