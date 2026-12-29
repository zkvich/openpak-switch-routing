#!/bin/sh
# Secondary LAN addresses for the self-hosted Rustendo backend, plus NAT rules that
# send the Switch's Rustendo traffic to it.
#
# The official Borealis client hardcodes the Rustendo edge IPs in its hosts file:
#   188.40.72.254  primary (accounts, BaaS, NEX, nncs1, connection test)
#   188.40.72.239  nat2 (nncs2)
# The gateway DNATs those addresses from the Switch to this server:
#   192.168.10.43  primary (sni-router on :8443, conntest on :8088, NEX on :60001, nncs1 on udp/10025)
#   192.168.10.44  nat2 (nncs2 on udp/10025)
# nginx already owns :80 and :443 on the primary gateway address 192.168.10.42.
PRIMARY_IP="${RUSTENDO_PRIMARY_IP:-192.168.10.43}"
NAT2_IP="${RUSTENDO_NAT2_IP:-192.168.10.44}"
SWITCH_IP="${RUSTENDO_SWITCH_IP:-192.168.10.214}"
OFFICIAL_PRIMARY="188.40.72.254"
OFFICIAL_NAT2="188.40.72.239"
LAN_IF="${WAN_IF:-enp3s0}"
SNI_PORT="${RUSTENDO_SNI_PORT:-8443}"
HTTP_PORT="${RUSTENDO_HTTP_PORT:-8088}"
IPT="iptables -w"

add_rule() {
    # add_rule <spec...>  (adds an iptables nat PREROUTING rule once)
    $IPT -t nat -C PREROUTING "$@" 2>/dev/null || $IPT -t nat -A PREROUTING "$@"
}

del_rule() {
    while $IPT -t nat -C PREROUTING "$@" 2>/dev/null; do $IPT -t nat -D PREROUTING "$@" || break; done
}

up() {
    ip addr replace "$PRIMARY_IP/32" dev "$LAN_IF"
    ip addr replace "$NAT2_IP/32" dev "$LAN_IF"

    # Direct connections to the secondary addresses (hosts file edited on the console).
    # DNAT, not REDIRECT: REDIRECT would rewrite the destination to the interface's primary
    # address (192.168.10.42), where nginx already owns 80/443.
    add_rule -d "$PRIMARY_IP/32" -p tcp --dport 443 -j DNAT --to-destination "$PRIMARY_IP:$SNI_PORT"
    add_rule -d "$PRIMARY_IP/32" -p tcp --dport 80 -j DNAT --to-destination "$PRIMARY_IP:$HTTP_PORT"

    # Switch traffic that still goes to the official Rustendo edge IPs.
    add_rule -s "$SWITCH_IP/32" -d "$OFFICIAL_PRIMARY/32" -p tcp --dport 443 -j DNAT --to-destination "$PRIMARY_IP:$SNI_PORT"
    add_rule -s "$SWITCH_IP/32" -d "$OFFICIAL_PRIMARY/32" -p tcp --dport 80 -j DNAT --to-destination "$PRIMARY_IP:$HTTP_PORT"
    add_rule -s "$SWITCH_IP/32" -d "$OFFICIAL_PRIMARY/32" -p tcp --dport 60001 -j DNAT --to-destination "$PRIMARY_IP:60001"
    add_rule -s "$SWITCH_IP/32" -d "$OFFICIAL_PRIMARY/32" -p udp --dport 10025 -j DNAT --to-destination "$PRIMARY_IP:10025"
    add_rule -s "$SWITCH_IP/32" -d "$OFFICIAL_NAT2/32" -p tcp --dport 443 -j DNAT --to-destination "$PRIMARY_IP:$SNI_PORT"
    add_rule -s "$SWITCH_IP/32" -d "$OFFICIAL_NAT2/32" -p udp --dport 10025 -j DNAT --to-destination "$NAT2_IP:10025"
}

down() {
    del_rule -s "$SWITCH_IP/32" -d "$OFFICIAL_PRIMARY/32" -p tcp --dport 443 -j DNAT --to-destination "$PRIMARY_IP:$SNI_PORT"
    del_rule -s "$SWITCH_IP/32" -d "$OFFICIAL_PRIMARY/32" -p tcp --dport 80 -j DNAT --to-destination "$PRIMARY_IP:$HTTP_PORT"
    del_rule -s "$SWITCH_IP/32" -d "$OFFICIAL_PRIMARY/32" -p tcp --dport 60001 -j DNAT --to-destination "$PRIMARY_IP:60001"
    del_rule -s "$SWITCH_IP/32" -d "$OFFICIAL_PRIMARY/32" -p udp --dport 10025 -j DNAT --to-destination "$PRIMARY_IP:10025"
    del_rule -s "$SWITCH_IP/32" -d "$OFFICIAL_NAT2/32" -p tcp --dport 443 -j DNAT --to-destination "$PRIMARY_IP:$SNI_PORT"
    del_rule -s "$SWITCH_IP/32" -d "$OFFICIAL_NAT2/32" -p udp --dport 10025 -j DNAT --to-destination "$NAT2_IP:10025"
    del_rule -d "$PRIMARY_IP/32" -p tcp --dport 443 -j DNAT --to-destination "$PRIMARY_IP:$SNI_PORT"
    del_rule -d "$PRIMARY_IP/32" -p tcp --dport 80 -j DNAT --to-destination "$PRIMARY_IP:$HTTP_PORT"
    # clean up the earlier REDIRECT variant if it is still present
    del_rule -d "$PRIMARY_IP/32" -p tcp --dport 443 -j REDIRECT --to-ports "$SNI_PORT"
    del_rule -d "$PRIMARY_IP/32" -p tcp --dport 80 -j REDIRECT --to-ports "$HTTP_PORT"
    ip addr del "$PRIMARY_IP/32" dev "$LAN_IF" 2>/dev/null || true
    ip addr del "$NAT2_IP/32" dev "$LAN_IF" 2>/dev/null || true
}

status() {
    ip -4 addr show dev "$LAN_IF" | grep -E "$PRIMARY_IP|$NAT2_IP" || true
    $IPT -t nat -S PREROUTING | grep -E "$PRIMARY_IP|$OFFICIAL_PRIMARY|$OFFICIAL_NAT2" || true
}

case "${1:-up}" in
    up) up ;;
    down) down ;;
    status) status ;;
    *) echo "usage: $0 {up|down|status}" >&2; exit 2 ;;
esac
