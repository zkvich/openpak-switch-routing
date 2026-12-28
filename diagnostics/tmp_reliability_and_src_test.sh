#!/bin/bash
set -u
TESTIP=192.168.10.252
cleanup() {
  iptables -t nat -D POSTROUTING -s "$TESTIP/32" -o enp3s0 -j RETURN 2>/dev/null || true
  ip addr del "$TESTIP/32" dev enp3s0 2>/dev/null || true
}
trap cleanup EXIT
if ip -4 addr show | grep -q "inet $TESTIP/"; then echo "test IP exists; abort"; exit 1; fi
ip addr add "$TESTIP/32" dev enp3s0
iptables -t nat -I POSTROUTING 1 -s "$TESTIP/32" -o enp3s0 -j RETURN

echo "=== source $TESTIP (bypasses gateway SNAT like Switch direct path) ==="
for spec in \
 'https://openpak.org/|' \
 'https://openpak.org/api/v1/network/profile?platform=switch|' \
 'https://openpak.org/api/v1/network/ceiling|' \
 'https://openpak.org/api/v1/network/ca.pem|' \
 'https://hac.lp1.savanna.srv.nintendo.net/top|hac.lp1.savanna.srv.nintendo.net:443:145.241.199.19' \
 'https://web-lp1.share.srv.nintendo.net/|web-lp1.share.srv.nintendo.net:443:145.241.199.19' ; do
  url=${spec%%|*}; res=${spec#*|}
  printf '%-62s ' "$url"
  if [ -n "$res" ]; then
    curl -k -4 -sS -m 12 --interface "$TESTIP" --resolve "$res" -o /dev/null -w 'code=%{http_code} dns=%{time_namelookup} conn=%{time_connect} tls=%{time_appconnect} total=%{time_total} size=%{size_download} ip=%{remote_ip}\n' "$url" || echo "curl_rc=$?"
  else
    curl -k -4 -sS -m 12 --interface "$TESTIP" -o /dev/null -w 'code=%{http_code} dns=%{time_namelookup} conn=%{time_connect} tls=%{time_appconnect} total=%{time_total} size=%{size_download} ip=%{remote_ip}\n' "$url" || echo "curl_rc=$?"
  fi
done
cleanup
trap - EXIT

echo "=== gateway source, 5 rounds x key URLs ==="
for round in 1 2 3 4 5; do
  echo "-- round $round --"
  for u in 'https://openpak.org/' 'https://openpak.org/api/v1/network/profile?platform=switch' 'https://openpak.org/api/v1/network/ceiling' ; do
    printf '%-60s ' "$u"
    curl -4 -sS -m 12 -o /dev/null -w 'code=%{http_code} dns=%{time_namelookup} conn=%{time_connect} tls=%{time_appconnect} ttfb=%{time_starttransfer} total=%{time_total} size=%{size_download}\n' "$u" || echo "curl_rc=$?"
  done
done

echo "=== concurrent 4x profile fetch ==="
for i in 1 2 3 4; do
  curl -4 -sS -m 12 -o /dev/null -w "worker$i code=%{http_code} total=%{time_total} size=%{size_download}\n" 'https://openpak.org/api/v1/network/profile?platform=switch' &
done
wait

echo "=== switch presence ==="
ping -c 1 -W 1 192.168.10.214 >/dev/null 2>&1 && echo "192.168.10.214 ping OK" || echo "192.168.10.214 offline"
ip neigh show | grep -E '192\.168\.10\.214\b' || true
