#!/bin/bash
set -u
echo "=== time ==="
date -Is
echo "=== Switch 192.168.10.214 ==="
ping -c 2 -W 1 192.168.10.214 >/dev/null 2>&1 && echo "ONLINE (ping)" || echo "offline (no ping)"
ip neigh show | grep -E '192\.168\.10\.214\b' || echo "no neigh entry"
echo "=== hosts on LAN (neigh reachable/stale/delay) ==="
ip neigh show dev enp3s0 | grep -Ev 'FAILED|INCOMPLETE' | sort -V
echo "=== zapret2 ==="
systemctl is-enabled zapret2; systemctl is-active zapret2
echo "--- config ---"
grep -Ev '^\s*(#|$)' /opt/zapret2/config
echo "--- hostlist count ---"
wc -l /opt/zapret2/ipset/zapret-hosts-user.txt
echo "--- nft counters ---"
nft list table inet zapret2 2>/dev/null | head -80
echo "=== other services ==="
for s in awg-quick@awg0 xray openpak-routing awg-panel xray-panel dnsmasq; do printf '%-22s enabled=%s active=%s\n' "$s" "$(systemctl is-enabled "$s" 2>/dev/null || echo n/a)" "$(systemctl is-active "$s" 2>/dev/null || echo n/a)"; done
echo "=== ip addr / route ==="
ip -4 addr show enp3s0 | grep -E 'inet '
ip route show | head -10
