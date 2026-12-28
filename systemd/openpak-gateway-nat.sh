#!/bin/sh
# Make the Linux gateway forward and NAT the Nintendo Switch.
# Also redirect the console's DNS queries (for example to blocked 8.8.8.8)
# to the working dnsmasq on this gateway.
SWITCH_IP="${SWITCH_IP:-192.168.10.214}"
WAN_IF="${WAN_IF:-enp3s0}"
DNS_IP="${DNS_IP:-192.168.10.42}"
IPT="iptables -w"

client_up() {
    client_ip="$1"
    [ -n "$client_ip" ] || return 0
    $IPT -C FORWARD -s "$client_ip/32" -j ACCEPT 2>/dev/null || \
        $IPT -I FORWARD 1 -s "$client_ip/32" -j ACCEPT
    $IPT -C FORWARD -d "$client_ip/32" -j ACCEPT 2>/dev/null || \
        $IPT -I FORWARD 1 -d "$client_ip/32" -j ACCEPT
    $IPT -t nat -C POSTROUTING -s "$client_ip/32" -o "$WAN_IF" -j MASQUERADE 2>/dev/null || \
        $IPT -t nat -A POSTROUTING -s "$client_ip/32" -o "$WAN_IF" -j MASQUERADE
    $IPT -t nat -C PREROUTING -s "$client_ip/32" -p udp --dport 53 -j DNAT --to-destination "$DNS_IP:53" 2>/dev/null || \
        $IPT -t nat -I PREROUTING 1 -s "$client_ip/32" -p udp --dport 53 -j DNAT --to-destination "$DNS_IP:53"
    $IPT -t nat -C PREROUTING -s "$client_ip/32" -p tcp --dport 53 -j DNAT --to-destination "$DNS_IP:53" 2>/dev/null || \
        $IPT -t nat -I PREROUTING 1 -s "$client_ip/32" -p tcp --dport 53 -j DNAT --to-destination "$DNS_IP:53"
}

client_down() {
    client_ip="$1"
    [ -n "$client_ip" ] || return 0
    while $IPT -C FORWARD -s "$client_ip/32" -j ACCEPT 2>/dev/null; do
        $IPT -D FORWARD -s "$client_ip/32" -j ACCEPT
    done
    while $IPT -C FORWARD -d "$client_ip/32" -j ACCEPT 2>/dev/null; do
        $IPT -D FORWARD -d "$client_ip/32" -j ACCEPT
    done
    while $IPT -t nat -C POSTROUTING -s "$client_ip/32" -o "$WAN_IF" -j MASQUERADE 2>/dev/null; do
        $IPT -t nat -D POSTROUTING -s "$client_ip/32" -o "$WAN_IF" -j MASQUERADE
    done
    while $IPT -t nat -C PREROUTING -s "$client_ip/32" -p udp --dport 53 -j DNAT --to-destination "$DNS_IP:53" 2>/dev/null; do
        $IPT -t nat -D PREROUTING -s "$client_ip/32" -p udp --dport 53 -j DNAT --to-destination "$DNS_IP:53"
    done
    while $IPT -t nat -C PREROUTING -s "$client_ip/32" -p tcp --dport 53 -j DNAT --to-destination "$DNS_IP:53" 2>/dev/null; do
        $IPT -t nat -D PREROUTING -s "$client_ip/32" -p tcp --dport 53 -j DNAT --to-destination "$DNS_IP:53"
    done
}

up() {
    sysctl -q -w net.ipv4.ip_forward=1
    sysctl -q -w net.ipv4.conf.all.send_redirects=0
    sysctl -q -w "net.ipv4.conf.$WAN_IF.send_redirects=0"
    client_up "$SWITCH_IP"
}

down() {
    client_down "$SWITCH_IP"
}

status() {
    echo "--- $SWITCH_IP ---"
    $IPT -S FORWARD | grep -F "$SWITCH_IP/32" || true
    $IPT -t nat -S POSTROUTING | grep -F "$SWITCH_IP/32" || true
    $IPT -t nat -S PREROUTING | grep -F "$SWITCH_IP/32" || true
}

case "${1:-up}" in
    up) up ;;
    down) down ;;
    status) status ;;
    *) echo "usage: $0 {up|down|status}" >&2; exit 2 ;;
esac
