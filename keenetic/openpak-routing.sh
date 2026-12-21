#!/bin/sh
# OpenPak + Nintendo Switch policy routing for Keenetic + Entware.
#
# Uses Entware ip-full (ip rule/ip route) and Entware iptables (mark TCP and
# UDP to OpenPak, MSS clamp, masquerade). The tunnel itself is created by Keenetic (native
# WireGuard client) or by wireguard-go from Entware.
#
# Config: /opt/etc/openpak-routing.conf
# Usage:  openpak-routing.sh [start|stop|reload]

CONF="${CONF:-/opt/etc/openpak-routing.conf}"
[ -f "$CONF" ] && . "$CONF"

TUNNEL_IF="${TUNNEL_IF:-wg0}"
LAN_IF="${LAN_IF:-br0}"
SWITCH_IP="${SWITCH_IP:-}"
LAN_NET="${LAN_NET:-192.168.1.0/24}"
OPENPAK_V4="${OPENPAK_V4:-145.241.199.19 145.241.228.207}"
TUNNEL_MTU="${TUNNEL_MTU:-1180}"
MSS_TUNNEL="${MSS_TUNNEL:-1140}"
MSS_DIRECT="${MSS_DIRECT:-}"
FWMARK="${FWMARK:-0x50}"
TABLE="${TABLE:-51820}"
PREF_TUNNEL="${PREF_TUNNEL:-50}"
WAIT_SEC="${WAIT_SEC:-120}"

IP4="${IP4:-/opt/sbin/ip}"
[ -x "$IP4" ] || IP4="$(command -v ip)"
IPT="${IPT:-/opt/sbin/iptables}"
[ -x "$IPT" ] || IPT="$(command -v iptables)"

MARK_CHAIN="OPENPAK_MARK"
MSS_CHAIN="OPENPAK_MSS"
NAT_CHAIN="OPENPAK_MASQ"

log() { logger -t openpak-routing "$*" 2>/dev/null || echo "openpak-routing: $*"; }

iface_up() { "$IP4" link show dev "$1" 2>/dev/null | grep -qE 'state (UNKNOWN|UP)|LOWER_UP'; }

wait_tunnel() {
  i=0
  while [ "$i" -lt "$WAIT_SEC" ]; do
    iface_up "$TUNNEL_IF" && return 0
    sleep 1
    i=$((i + 1))
  done
  return 1
}

resolve_lan_net() {
  [ -n "$LAN_NET" ] && return 0
  LAN_NET="$("$IP4" -4 route show dev "$LAN_IF" scope link 2>/dev/null | awk '{print $1; exit}')"
  [ -n "$LAN_NET" ] || { log "cannot detect LAN network on $LAN_IF"; return 1; }
}

resolve_wan_dev() {
  WAN_DEV=""
  [ -n "$MSS_DIRECT" ] || return 0
  WAN_DEV="$("$IP4" -4 route show default table main 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="dev") {print $(i+1); exit}}')"
}

# iptables helpers: (-C returns 0 if rule exists)
ipt_has() { "$IPT" "$@" >/dev/null 2>&1; }

ensure_jump() {
  table="$1"; parent="$2"; chain="$3"
  ipt_has -t "$table" -A "$parent" -j "$chain" || "$IPT" -t "$table" -A "$parent" -j "$chain"
}

remove_jump() {
  table="$1"; parent="$2"; chain="$3"
  while ipt_has -t "$table" -D "$parent" -j "$chain"; do :; done
}

start() {
  if ! wait_tunnel; then
    log "tunnel $TUNNEL_IF not found after ${WAIT_SEC}s"
    return 1
  fi
  resolve_lan_net || return 1
  resolve_wan_dev

  "$IP4" link set dev "$TUNNEL_IF" mtu "$TUNNEL_MTU" 2>/dev/null || true

  # Policy routing: marked packets -> tunnel table; main table untouched.
  "$IP4" route replace default dev "$TUNNEL_IF" table "$TABLE" || return 1
  "$IP4" rule del pref "$PREF_TUNNEL" 2>/dev/null || true
  "$IP4" rule add fwmark "$FWMARK"/"$FWMARK" lookup "$TABLE" pref "$PREF_TUNNEL" || return 1

  SRC_NET="$LAN_NET"
  [ -n "$SWITCH_IP" ] && SRC_NET="$SWITCH_IP"

  # --- mangle: mark TCP and UDP to OpenPak (store + Pia servers) ---
  "$IPT" -t mangle -N "$MARK_CHAIN" 2>/dev/null || true
  "$IPT" -t mangle -F "$MARK_CHAIN"
  ensure_jump mangle PREROUTING "$MARK_CHAIN"
  for IP in $OPENPAK_V4; do
    for proto in tcp udp; do
      "$IPT" -t mangle -A "$MARK_CHAIN" -i "$LAN_IF" -s "$SRC_NET" -d "$IP" \
        -p "$proto" -j MARK --set-mark "$FWMARK"
    done
  done

  # --- mangle: MSS clamp for tunnel (and optionally direct WAN) ---
  "$IPT" -t mangle -N "$MSS_CHAIN" 2>/dev/null || true
  "$IPT" -t mangle -F "$MSS_CHAIN"
  ensure_jump mangle FORWARD "$MSS_CHAIN"
  "$IPT" -t mangle -A "$MSS_CHAIN" -o "$TUNNEL_IF" -p tcp --tcp-flags SYN,RST SYN \
    -j TCPMSS --set-mss "$MSS_TUNNEL"
  if [ -n "$MSS_DIRECT" ] && [ -n "$WAN_DEV" ]; then
    "$IPT" -t mangle -A "$MSS_CHAIN" -o "$WAN_DEV" -p tcp --tcp-flags SYN,RST SYN \
      -j TCPMSS --set-mss "$MSS_DIRECT"
  fi

  # --- nat: masquerade into tunnel ---
  "$IPT" -t nat -N "$NAT_CHAIN" 2>/dev/null || true
  "$IPT" -t nat -F "$NAT_CHAIN"
  ensure_jump nat POSTROUTING "$NAT_CHAIN"
  "$IPT" -t nat -A "$NAT_CHAIN" -o "$TUNNEL_IF" -s "$LAN_NET" -j MASQUERADE

  log "started: tcp -> $TUNNEL_IF ($OPENPAK_V4), source $SRC_NET on $LAN_IF"
}

stop() {
  for spec in "mangle PREROUTING $MARK_CHAIN" "mangle FORWARD $MSS_CHAIN" "nat POSTROUTING $NAT_CHAIN"; do
    set -- $spec
    remove_jump "$1" "$2" "$3"
    "$IPT" -t "$1" -F "$3" 2>/dev/null || true
    "$IPT" -t "$1" -X "$3" 2>/dev/null || true
  done
  "$IP4" rule del pref "$PREF_TUNNEL" 2>/dev/null || true
  log "stopped"
}

case "${1:-start}" in
  start) start ;;
  stop) stop ;;
  reload|restart) stop; start ;;
  *) echo "Usage: $0 [start|stop|reload]" >&2; exit 2 ;;
esac
