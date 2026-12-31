# Rustendo self-host на шлюзе

Свой бэкенд Rustendo (публичная сборка `Backend`) на Debian-шлюзе `192.168.10.42` для Switch
`192.168.10.214`. Нужен, чтобы консоль работала с Rustendo, даже когда официальные серверы
Rustendo (`188.40.72.254` / `188.40.72.239`) недоступны или вход обрывается ошибкой
`2123-0011`.

## Как это работает

- Официальный клиент **Borealis** (`borealis.nro`, режим Rustendo) прописывает в hosts консоли
  два захардкоженных адреса: `188.40.72.254` (основной: sni-router, NEX, nncs1, проверка
  соединения) и `188.40.72.239` (второй NAT-check, nncs2). Патчи `exefs`/`nro_patches` из
  Borealis отключают проверку CA у игр и браузера.
- Менять hosts на SD-карте не нужно: шлюз сам перехватывает трафик Switch к этим двум адресам
  через DNAT и отправляет его на локальные адреса шлюза:
  - `192.168.10.43` — основной: `sni-router` на `:8443` (443→8443), проверка соединения
    `:8088` (80→8088), NEX secure на `:60001`, `nncs1` на UDP `10025`;
  - `192.168.10.44` — второй NAT-check (`nncs2`) на UDP `10025`.
- `nginx` на шлюзе уже занимает `:80` и `:443` на основном адресе `192.168.10.42`, поэтому
  Rustendo слушает отдельные адреса `.43`/`.44`, а TLS-маршрутизацией по SNI занимается
  `sni-router` из самого Rustendo.
- Аккаунт Rustendo создаётся на встроенной странице `http://192.168.10.42:18080/`; она же
  отвечает на `accounts.nintendo.com` при привязке аккаунта с консоли. Для ACNH подняты
  `nex-auth`, `nex-secure` и `datastore-api`.

## Установка (Debian 12/13, root)

1. Собрать Rustendo из исходников (`https://github.com/RustendoNetwork/Backend`):

   ```sh
   curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path --profile minimal
   . "$HOME/.cargo/env"
   git clone --depth=1 https://github.com/RustendoNetwork/Backend /opt/rustendo-src
   cd /opt/rustendo-src && cargo build --release --locked
   ```

   На шлюзе с 3.6 ГБ RAM сборка шла с `CARGO_BUILD_JOBS=2` (помогает swap).

2. Скопировать `rustendo/` на шлюз и запустить установщик:

   ```sh
   bash rustendo/install-gateway.sh
   ```

   Скрипт создаёт пользователя `rustendo`, ставит бинарник в `/opt/rustendo`, генерирует
   приватный CA и сертификат (`data/certs`, `scripts/dev-certs.sh`), создаёт
   `/opt/rustendo/rustendo.env` со случайными ключами, ставит скрипты и systemd-юниты,
   включает и запускает сервисы. Повторный запуск обновляет бинарник и перезапускает службы,
   не меняя ключи и базу.

3. Создать аккаунт: открыть `http://192.168.10.42:18080/`, зарегистрироваться (имя 3–16
   символов, пароль от 8).

4. На Switch (Borealis уже в режиме Rustendo): **Системные настройки → Пользователи → выбрать
   пользователя → Привязать аккаунт Nintendo** и войти именем/паролем Rustendo. После привязки
   запустить Animal Crossing: New Horizons и проверить онлайн.

## Проверка

```sh
for u in rustendo-net rustendo-conntest rustendo-all rustendo-nex-auth rustendo-nex-secure rustendo-datastore; do
  systemctl is-active "$u"
done
iptables -t nat -S PREROUTING | grep -E '192.168.10.4[34]|188.40.72'
curl -sS -D - -o /dev/null http://192.168.10.43/ | head -5        # 200, X-Organization: Nintendo
curl -sS -o /dev/null -w '%{http_code}\n' http://192.168.10.42:18080/
curl -sk --resolve accounts.nintendo.com:443:192.168.10.43 -o /dev/null -w '%{http_code}\n' https://accounts.nintendo.com/
journalctl -u rustendo-all -u rustendo-nex-auth -u rustendo-nex-secure -u rustendo-datastore -f
```

Успешная привязка видна в логах как запросы `nalink`/`req` (accounts, baas, vermillion), вход в
игру — как `sni: routed host=...` и `nex-auth`/`nex-secure`. В локальной сборке вход BaaS
дополнительно логируется строками `nalink: baas: login ok ...` или `nalink: baas: login refused ...`
(диагностическая правка поверх upstream, см. `docs/WORKLOG.md`, раздел 10.1).

## Файлы

- `install-gateway.sh` — установщик/обновление на шлюзе (Debian).
- `rustendo.env.example` — пример `/opt/rustendo/rustendo.env` (секреты генерируются установщиком).
- `rustendo-net.sh` — адреса `.43`/`.44` и правила DNAT в `PREROUTING` (`up|down|status`).
- `rustendo-conntest.py` — HTTP-ответ `200` с `X-Organization: Nintendo` на `:8088`.
- `rustendo-net.service`, `rustendo-conntest.service`, `rustendo-all.service`,
  `rustendo-nex-auth.service`, `rustendo-nex-secure.service`, `rustendo-datastore.service` —
  systemd-юниты (автозапуск после загрузки).

## Заметки

- Если на Switch нажать в Borealis «Rustendo» заново, hosts перезапишутся на официальные
  `188.40.72.254`/`188.40.72.239` — перехват на шлюзе продолжит работать, менять ничего не нужно.
- `nex-secure` слушает `:60001` на всех адресах (`0.0.0.0`), чтобы игра могла подключиться к
  secure-серверу по тикету; остальные сервисы слушают loopback за `sni-router`.
- Порты `80/443` на `192.168.10.42` не трогаются (nginx), `8080` занят Docker (kiwix), поэтому
  страница аккаунта вынесена на `:18080`.
- Секреты (`rustendo.env`, `data/signing_key.pem`, `data/certs/ca.key`) в git не хранить.
- Удаление: `systemctl disable --now rustendo-net rustendo-conntest rustendo-all rustendo-nex-auth rustendo-nex-secure rustendo-datastore`, затем `bash /usr/local/sbin/rustendo-net.sh down` и удалить юниты и `/opt/rustendo`.
