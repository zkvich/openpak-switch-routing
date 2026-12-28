#!/bin/sh
# Temporarily disable AWG + Xray and clean up their routing/firewall leftovers.
set -u

echo "=== BEFORE ==="
ip -br link show awg0 2>/dev/null || echo "awg0 absent"
ip rule show

# Stop UI/panel services first, then the data-plane services.
for svc in awg-panel xray-panel awg-quick@awg0 xray openpak-routing; do
  systemctl stop "$svc" 2>/dev/null || true
done
for svc in awg-panel xray-panel awg-quick@awg0 xray openpak-routing; do
  systemctl disable "$svc" 2>/dev/null || true
done

# Make sure awg0 is gone.
for i in 1 2 3 4 5; do
  ip link show awg0 >/dev/null 2>&1 || break
  sleep 1
done
if ip link show awg0 >/dev/null 2>&1; then
  ip link set awg0 down 2>/dev/null || true
  ip link del awg0 2>/dev/null || true
fi

# Remove policy rules left by awg-quick / old openpak-routing.
for p in 40 41 42 43 44 45 46 47 48 49 50 51 100; do
  ip rule del pref "$p" 2>/dev/null || true
done
# Keep LAN traffic explicitly on the main table (direct WAN).
ip rule add from all iif enp3s0 lookup main pref 45 2>/dev/null || true
ip route flush cache 2>/dev/null || true

# Remove the AWG_GATEWAY jump/chain (it drops direct LAN -> WAN traffic).
while iptables -C FORWARD -j AWG_GATEWAY 2>/dev/null; do
  iptables -D FORWARD -j AWG_GATEWAY
done
iptables -F AWG_GATEWAY 2>/dev/null || true
iptables -X AWG_GATEWAY 2>/dev/null || true

# Remove awg0 masquerade rules.
while iptables -t nat -C POSTROUTING -s 192.168.10.0/24 -o awg0 -j MASQUERADE 2>/dev/null; do
  iptables -t nat -D POSTROUTING -s 192.168.10.0/24 -o awg0 -j MASQUERADE
done
while iptables -t nat -C POSTROUTING -s 192.168.10.0/24 ! -d 192.168.10.0/24 -o awg0 -j MASQUERADE 2>/dev/null; do
  iptables -t nat -D POSTROUTING -s 192.168.10.0/24 ! -d 192.168.10.0/24 -o awg0 -j MASQUERADE
done

# Keep ICMP redirects off toward the Switch.
sysctl -qw net.ipv4.conf.all.send_redirects=0
sysctl -qw net.ipv4.conf.default.send_redirects=0
sysctl -qw net.ipv4.conf.enp3s0.send_redirects=0

echo "=== AFTER ==="
ip -br link show awg0 2>/dev/null || echo "awg0 gone"
ip rule show
echo "--- route table 51820 (should be empty) ---"
ip route show table 51820 2>/dev/null || true
echo "--- FORWARD ---"
iptables -S FORWARD | head -10
echo "--- POSTROUTING (nat) head ---"
iptables -t nat -S POSTROUTING | head -12
echo "--- services ---"
for svc in awg-quick@awg0 awg-panel xray xray-panel openpak-routing; do
  printf '%s: active=%s enabled=%s\n' "$svc" "$(systemctl is-active "$svc" 2>/dev/null)" "$(systemctl is-enabled "$svc" 2>/dev/null)"
done
