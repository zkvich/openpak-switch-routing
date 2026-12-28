#!/bin/bash
set -u
echo "=== services ==="
systemctl is-active zapret2 awg-quick@awg0 xray openpak-routing 2>&1 || true
systemctl is-enabled zapret2 awg-quick@awg0 xray openpak-routing 2>&1 || true
echo "=== interfaces/rules ==="
ip -br link show enp3s0
ip -br addr show enp3s0
ip rule show
ip route get 145.241.199.19
ip route get 1.1.1.1
echo "=== switch neighbour ==="
ip neigh show 192.168.10.214 || true
echo "=== openpak.org over zapret2 ==="
for u in 'https://openpak.org/' 'https://openpak.org/api/v1/network/profile?platform=switch' 'https://openpak.org/api/v1/network/ceiling' 'https://openpak.org/api/v1/network/ca.pem'; do
  printf '%-62s ' "$u"
  curl -4 -sS -m 12 -o /dev/null -w 'code=%{http_code} time=%{time_total} size=%{size_download}\n' "$u" || echo "curl_rc=$?"
done
echo "=== direct 145.241.199.19:443 TLS/HTTP checks ==="
for h in 'hac.lp1.savanna.srv.nintendo.net' 'openpak.org'; do
  printf '%-40s ' "$h"
  curl -k -sS -m 12 --connect-timeout 5 --resolve "$h:443:145.241.199.19" -o /tmp/direct-check.out -w 'code=%{http_code} connect=%{time_connect} ttfb=%{time_starttransfer} total=%{time_total} size=%{size_download} remote=%{remote_ip}\n' "https://$h/top" || echo "curl_rc=$?"
  head -c 120 /tmp/direct-check.out 2>/dev/null | tr '\n' ' '; echo
done
echo "=== switch conntrack (if available) ==="
command -v conntrack >/dev/null && conntrack -L -s 192.168.10.214 2>/dev/null | head -40 || echo "conntrack tool not installed"
echo "=== iptables/nft NAT for switch ==="
nft list table ip nat 2>/dev/null | head -80
