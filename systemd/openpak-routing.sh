#!/bin/sh
# OpenPak + Nintendo Switch policy routing for a Linux gateway (systemd).
#
# Proven variant used on Debian: all TCP and UDP from the Switch to OpenPak
# servers (store 443/22181, Pia 10025/33334/33335) goes through the tunnel
# table; everything else (game P2P UDP, STUN, other games) goes directly
# through the main table (WAN).
#
# This is the tunnel variant and is NOT used when running the direct zapret2
# route (see zapret2/README.md): there the tunnel and this script are disabled
# and all Switch traffic, including UDP to OpenPak, goes directly.
#
# Usage: openpak-routing.sh [start|stop]

TUNNEL_IF="${TUNNEL_IF:-awg0}"
SWITCH_IP="${SWITCH_IP:-192.168.10.214}"
LAN_NET="${LAN_NET:-192.168.10.0/24}"
LAN_IF="${LAN_IF:-enp3s0}"
OPENPAK_V4="${OPENPAK_V4:-145.241.199.19 145.241.228.207}"
TUNNEL_MTU="${TUNNEL_MTU:-1180}"
MSS_TUNNEL="${MSS_TUNNEL:-1140}"
MSS_DIRECT="${MSS_DIRECT:-1240}"    # empty to disable direct-path clamp
TABLE="${TABLE:-51820}"
NFT_TABLE="${NFT_TABLE:-openpak_pbr}"
# Must be lower than the tunnel's auto rules (wg-quick/awg-quick normally add
# lookup TABLE rules around pref 48/49), otherwise forwarded LAN traffic lands
# in the tunnel and the console gets NAT type D (WARP/CGNAT).
PREF_BASE="${PREF_BASE:-40}"
PREF_UDP_BASE="${PREF_UDP_BASE:-42}"
PREF_DIRECT="${PREF_DIRECT:-45}"

NFT="$(command -v nft || echo /usr/sbin/nft)"

log() { logger -t openpak-routing "$*" 2>/dev/null || echo "openpak-routing: $*"; }

iface_exists() { ip link show dev "$1" >/dev/null 2>&1; }

build_nft() {
  {
    echo "table ip $NFT_TABLE"
    echo "delete table ip $NFT_TABLE"
    echo "table ip $NFT_TABLE {"
    echo "  chain mss {"
    echo "    type filter hook forward priority mangle; policy accept;"
    echo "    oifname \"$TUNNEL_IF\" tcp flags syn tcp option maxseg size set $MSS_TUNNEL"
    if [ -n "$MSS_DIRECT" ] && [ -n "$WAN_DEV" ]; then
      echo "    oifname \"$WAN_DEV\" tcp flags syn tcp option maxseg size set $MSS_DIRECT"
    fi
    echo "  }"
    echo "  chain postrouting {"
    echo "    type nat hook postrouting priority srcnat; policy accept;"
    if [ -n "$WAN_DEV" ] && [ "$WAN_DEV" = "$LAN_IF" ]; then
      # Same L2 segment as the upstream router: direct traffic from the Switch
      # keeps its LAN source address so the router NATs it once (no double NAT).
      echo "    oifname \"$WAN_DEV\" ip saddr $SWITCH_IP return"
    fi
    echo "    oifname \"$TUNNEL_IF\" ip saddr $LAN_NET masquerade"
    echo "  }"
    echo "}"
  } | "$NFT" -f -
}

start() {
  if ! iface_exists "$TUNNEL_IF"; then
    log "tunnel $TUNNEL_IF not found"
    return 1
  fi
  WAN_DEV="$(ip -4 route show default table main 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="dev") {print $(i+1); exit}}')"
  ip link set dev "$TUNNEL_IF" mtu "$TUNNEL_MTU" 2>/dev/null || true

  # Drop legacy prefs left by older versions of this script (50/51 and 100).
  for P in 50 51 100; do
    ip rule del pref "$P" 2>/dev/null || true
  done

  # Per-destination rules: TCP and UDP from the Switch to OpenPak servers go
  # to the tunnel table. Pia handshake replies (UDP 10025 etc.) only come back
  # this way; peer P2P uses other IPs and stays direct.
  PREF="$PREF_BASE"
  for IP in $OPENPAK_V4; do
    ip rule del pref "$PREF" 2>/dev/null || true
    ip rule add from "$SWITCH_IP" to "$IP" ipproto tcp lookup "$TABLE" pref "$PREF" || return 1
    PREF=$((PREF + 1))
  done
  PREF="$PREF_UDP_BASE"
  for IP in $OPENPAK_V4; do
    ip rule del pref "$PREF" 2>/dev/null || true
    ip rule add from "$SWITCH_IP" to "$IP" ipproto udp lookup "$TABLE" pref "$PREF" || return 1
    PREF=$((PREF + 1))
  done

  # Keep LAN-originated traffic on the main table (direct WAN), even if the tunnel
  # installs its own default route in other tables. Must stay before the tunnel's
  # auto rules (48/49 with awg-quick), otherwise every game gets NAT D.
  ip rule del pref "$PREF_DIRECT" 2>/dev/null || true
  ip rule add from all iif "$LAN_IF" lookup main pref "$PREF_DIRECT" 2>/dev/null || true

  build_nft || return 1
  log "started: $SWITCH_IP tcp+udp -> $TUNNEL_IF ($OPENPAK_V4)"
}

stop() {
  PREF="$PREF_BASE"
  for IP in $OPENPAK_V4; do
    ip rule del pref "$PREF" 2>/dev/null || true
    PREF=$((PREF + 1))
  done
  PREF="$PREF_UDP_BASE"
  for IP in $OPENPAK_V4; do
    ip rule del pref "$PREF" 2>/dev/null || true
    PREF=$((PREF + 1))
  done
  ip rule del pref "$PREF_DIRECT" 2>/dev/null || true
  "$NFT" delete table ip "$NFT_TABLE" 2>/dev/null || true
  log "stopped"
}

case "${1:-start}" in
  start) start ;;
  stop) stop ;;
  *) echo "Usage: $0 [start|stop]" >&2; exit 2 ;;
esac
