#!/bin/bash
# Install or update the self-hosted Rustendo backend on the Debian gateway.
# Expects the Rustendo source tree (Backend) at $RUSTENDO_SRC or a built binary at $RUSTENDO_BIN.
# Usage: sudo bash rustendo/install-gateway.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="${RUSTENDO_DIR:-/opt/rustendo}"
SRC="${RUSTENDO_SRC:-/opt/rustendo-src}"
BIN="${RUSTENDO_BIN:-$SRC/target/release/rustendo}"
PRIMARY_IP="${RUSTENDO_PRIMARY_IP:-192.168.10.43}"
NAT2_IP="${RUSTENDO_NAT2_IP:-192.168.10.44}"
GATEWAY_IP="${RUSTENDO_GATEWAY_IP:-192.168.10.42}"
SWITCH_IP="${RUSTENDO_SWITCH_IP:-192.168.10.214}"
LAN_IF="${RUSTENDO_LAN_IF:-enp3s0}"
WEB_PORT="${RUSTENDO_WEB_PORT:-18080}"

if [ "$(id -u)" -ne 0 ]; then
  echo "run as root: sudo bash $0" >&2
  exit 1
fi

if [ ! -x "$BIN" ]; then
  echo "rustendo binary not found at $BIN, building from $SRC ..."
  command -v cargo >/dev/null 2>&1 || {
    echo "cargo not found: install Rust toolchain first (see rustendo/README.md)" >&2
    exit 1
  }
  ( cd "$SRC" && cargo build --release --locked )
fi
if [ ! -f "$SRC/scripts/dev-certs.sh" ]; then
  echo "missing $SRC/scripts/dev-certs.sh (Rustendo source tree at RUSTENDO_SRC)" >&2
  exit 1
fi

if ! id rustendo >/dev/null 2>&1; then
  useradd --system --home-dir "$BASE" --shell /usr/sbin/nologin --user-group rustendo
fi
install -d -m 755 -o rustendo -g rustendo "$BASE" "$BASE/data" "$BASE/data/certs"

# Atomic binary replacement; a running service keeps the old inode until restarted.
install -m 755 -o root -g root "$BIN" "$BASE/rustendo.new"
mv -f "$BASE/rustendo.new" "$BASE/rustendo"

# Private CA + one server certificate covering every Nintendo/Rustendo hostname.
if [ ! -f "$BASE/data/certs/ca.key" ]; then
  ( cd "$BASE" && sh "$SRC/scripts/dev-certs.sh" "$BASE/data/certs" )
fi
chown -R rustendo:rustendo "$BASE/data"
chmod 600 "$BASE/data/certs/ca.key" "$BASE/data/certs/server.key"

# Environment file: secrets are generated once and kept on the gateway.
if [ ! -f "$BASE/rustendo.env" ]; then
  umask 077
  INTERNAL_KEY="$(openssl rand -hex 32)"
  SECURE_KEY="$(openssl rand -hex 32)"
  cat > "$BASE/rustendo.env" <<EOF
RUSTENDO_DATA_DIR=$BASE/data
RUSTENDO_INTERNAL_KEY=$INTERNAL_KEY

# Game server presets (Animal Crossing: New Horizons).
NEX_GAME=acnh
NEX_SECURE_KEY=$SECURE_KEY
NEX_ACCOUNT_URL=http://$GATEWAY_IP:$WEB_PORT
NEX_CERT_FILE=$BASE/data/certs/server.pem
NEX_KEY_FILE=$BASE/data/certs/server.key
NEX_SECURE_URL=prudps:/address=g2ee2e300-lp1.s.n.srv.nintendo.net;port=60001;CID=1;PID=2;sid=1;stream=10;type=2

# Core services (rustendo all). Backends listen on loopback behind sni-router.
SNI_LISTEN=$PRIMARY_IP:8443
DAUTH_LISTEN=127.0.0.1:8001
DAUTH_CERT_FILE=$BASE/data/certs/server.pem
DAUTH_KEY_FILE=$BASE/data/certs/server.key
ACCOUNT_LISTEN=127.0.0.1:8002
ACCOUNT_CERT_FILE=$BASE/data/certs/server.pem
ACCOUNT_KEY_FILE=$BASE/data/certs/server.key
ACCOUNT_WEB_LISTEN=$GATEWAY_IP:$WEB_PORT
SCSI_LISTEN=127.0.0.1:8003
SCSI_CERT_FILE=$BASE/data/certs/server.pem
SCSI_KEY_FILE=$BASE/data/certs/server.key
NNCS_LISTEN=$PRIMARY_IP:10025,$NAT2_IP:10025

# ACNH game servers.
NEX_AUTH_LISTEN=127.0.0.1:60000
NEX_SECURE_LISTEN=0.0.0.0:60001
NEX_SECURE_INTERNAL_LISTEN=127.0.0.1:60081
NEX_SECURE_INTERNAL_URL=http://127.0.0.1:60081
ACNH_API_LISTEN=127.0.0.1:8004
ACNH_API_CERT_FILE=$BASE/data/certs/server.pem
ACNH_API_KEY_FILE=$BASE/data/certs/server.key
EOF
  chown root:root "$BASE/rustendo.env"
  chmod 600 "$BASE/rustendo.env"
fi

# Helper scripts and systemd units.
install -m 755 -o root -g root "$SCRIPT_DIR/rustendo-net.sh" /usr/local/sbin/rustendo-net.sh
install -m 755 -o rustendo -g rustendo "$SCRIPT_DIR/rustendo-conntest.py" "$BASE/conntest.py"
for u in rustendo-net rustendo-conntest rustendo-all rustendo-nex-auth rustendo-nex-secure rustendo-datastore; do
  install -m 644 -o root -g root "$SCRIPT_DIR/$u.service" "/etc/systemd/system/$u.service"
done

systemctl daemon-reload
systemctl enable rustendo-net.service rustendo-conntest.service rustendo-all.service \
  rustendo-nex-auth.service rustendo-nex-secure.service rustendo-datastore.service
# Keep the launcher addresses of an existing rustendo-net.service in sync with the arguments.
mkdir -p /etc/systemd/system/rustendo-net.service.d
cat > /etc/systemd/system/rustendo-net.service.d/override.conf <<EOF
[Service]
Environment=RUSTENDO_PRIMARY_IP=$PRIMARY_IP
Environment=RUSTENDO_NAT2_IP=$NAT2_IP
Environment=RUSTENDO_GATEWAY_IP=$GATEWAY_IP
Environment=RUSTENDO_SWITCH_IP=$SWITCH_IP
Environment=WAN_IF=$LAN_IF
EOF
systemctl daemon-reload
systemctl restart rustendo-net.service
systemctl restart rustendo-conntest.service
systemctl restart rustendo-all.service rustendo-nex-auth.service rustendo-nex-secure.service rustendo-datastore.service
sleep 2
systemctl --no-pager --full status rustendo-net.service rustendo-conntest.service rustendo-all.service \
  rustendo-nex-auth.service rustendo-nex-secure.service rustendo-datastore.service \
  | grep -E '●|Active:|Main PID|error|Error' || true
