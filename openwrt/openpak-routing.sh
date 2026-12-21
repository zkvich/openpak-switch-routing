#!/bin/sh
# OpenPak + Nintendo Switch policy routing for OpenWrt (nftables / fw4).
#
# What it does:
#   - marks all TCP and UDP from the Switch (or whole LAN) to OpenPak servers
#     with FWMARK;
#   - routes marked packets through the tunnel table (awg0 / wg0);
#   - clamps TCP MSS for packets entering the tunnel (and optionally direct WAN);
#   - leaves everything else (game P2P UDP, STUN, other games) on the normal WAN path.
#
# The tunnel itself must be configured with "Table = off" (no default route in
# the main table); this script manages routing for the marked traffic only.
#
# Usage: openpak-routing.sh [start|stop|reload]

TUNNEL_IF="${TUNNEL_IF:-awg0}"          # tunnel interface name (awg0 / wg0)
WAN_IF="${WAN_IF:-wan}"                 # physical WAN device or logical name (resolved)
LAN_IF="${LAN_IF:-br-lan}"              # LAN bridge
SWITCH_IP="${SWITCH_IP:-}"              # Switch IP; empty = whole LAN_NET
LAN_NET="${LAN_NET:-}"                  # empty = auto-detect from LAN_IF
OPENPAK_V4="${OPENPAK_V4:-145.241.199.19 145.241.228.207}"
TUNNEL_MTU="${TUNNEL_MTU:-1180}"
MSS_TUNNEL="${MSS_TUNNEL:-1140}"
MSS_DIRECT="${MSS_DIRECT:-}"            # e.g. 1240 if WAN MTU is 1280; empty = off
FWMARK="${FWMARK:-0x50}"
TABLE="${TABLE:-51820}"
NFT_TABLE="${NFT_TABLE:-openpak_pbr}"

log() { logger -t openpak-routing "$*" 2>/dev/null || echo "openpak-routing: $*"; }

resolve_lan_net() {
  [ -n "$LAN_NET" ] && return 0
  LAN_NET="$(ip -4 route show dev "$LAN_IF" scope link 2>/dev/null | awk '{print $1; exit}')"
  [ -n "$LAN_NET" ] || { log "cannot detect LAN network on $LAN_IF"; return 1; }
}

resolve_wan_dev() {
  WAN_DEV="$WAN_IF"
  if ! ip link show dev "$WAN_DEV" >/dev/null 2>&1; then
    WAN_DEV="$(ip -4 route show default 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="dev") {print $(i+1); exit}}')"
  fi
}

addr_set() {
  # "1.2.3.4 5.6.7.8" -> "1.2.3.4, 5.6.7.8"
  echo "$OPENPAK_V4" | tr ' ' '\n' | sed '/^$/d' | paste -sd, - | sed 's/,/, /g'
}

build_nft() {
  ADDRS="$(addr_set)"
  [ -n "$ADDRS" ] || { log "OPENPAK_V4 is empty"; return 1; }
  SRC_NET="$LAN_NET"
  [ -n "$SWITCH_IP" ] && SRC_NET="$SWITCH_IP"

  {
    echo "table inet $NFT_TABLE"
    echo "delete table inet $NFT_TABLE"
    echo "table inet $NFT_TABLE {"
    echo "  chain prerouting {"
    echo "    type filter hook prerouting priority mangle; policy accept;"
    echo "    iifname \"$LAN_IF\" ip saddr $SRC_NET ip daddr { $ADDRS } meta l4proto { tcp, udp } meta mark set $FWMARK"
    echo "  }"
    echo "  chain forward_mss {"
    echo "    type filter hook forward priority -140; policy accept;"
    echo "    oifname \"$TUNNEL_IF\" tcp flags syn tcp option maxseg size set $MSS_TUNNEL"
    if [ -n "$MSS_DIRECT" ] && [ -n "$WAN_DEV" ]; then
      echo "    oifname \"$WAN_DEV\" tcp flags syn tcp option maxseg size set $MSS_DIRECT"
    fi
    echo "  }"
    echo "  chain postrouting {"
    echo "    type nat hook postrouting priority srcnat; policy accept;"
    echo "    oifname \"$TUNNEL_IF\" ip saddr $LAN_NET masquerade"
    echo "  }"
    echo "}"
  } | nft -f -
}

start() {
  if ! ip link show dev "$TUNNEL_IF" >/dev/null 2>&1; then
    log "tunnel $TUNNEL_IF not found"
    return 1
  fi
  resolve_lan_net || return 1
  resolve_wan_dev

  ip link set dev "$TUNNEL_IF" mtu "$TUNNEL_MTU" 2>/dev/null || true

  # Default route for marked traffic only (main table is untouched).
  ip route replace default dev "$TUNNEL_IF" table "$TABLE"

  ip rule del pref 50 2>/dev/null || true
  ip rule add fwmark "$FWMARK"/"$FWMARK" lookup "$TABLE" pref 50

  build_nft || return 1

  sysctl -q -w net.ipv4.ip_forward=1 2>/dev/null || true
  log "started: tcp -> $TUNNEL_IF ($OPENPAK_V4), source $LAN_IF/$SWITCH_IP (net $LAN_NET)"
}

stop() {
  ip rule del pref 50 2>/dev/null || true
  ip route flush table "$TABLE" 2>/dev/null || true
  nft delete table inet "$NFT_TABLE" 2>/dev/null || true
  log "stopped"
}

case "${1:-start}" in
  start) start ;;
  stop) stop ;;
  reload) stop; start ;;
  *) echo "Usage: $0 [start|stop|reload]" >&2; exit 2 ;;
esac
