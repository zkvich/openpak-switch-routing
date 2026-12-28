#!/bin/bash
set -u
echo "=== redirected hostnames via 145.241.199.19:443 ==="
for h in hac.lp1.savanna.srv.nintendo.net web-lp1.share.srv.nintendo.net api.accounts.nintendo.com www.ea.com api.minecraftservices.com news-lp1.pokemon-home.com; do
  printf '%-45s ' "$h"
  curl -k -4 -sS -m 12 --connect-timeout 5 --resolve "$h:443:145.241.199.19" -o /tmp/redir-test.out -w 'code=%{http_code} total=%{time_total} size=%{size_download}\n' "https://$h/top" || echo "curl_rc=$? size=$(stat -c %s /tmp/redir-test.out 2>/dev/null || echo 0)"
done
echo "=== openpak.org normal ==="
curl -4 -sS -m 12 -o /dev/null -w 'root code=%{http_code} total=%{time_total} size=%{size_download}\n' https://openpak.org/ || true
curl -4 -sS -m 12 -o /dev/null -w 'profile code=%{http_code} total=%{time_total} size=%{size_download}\n' 'https://openpak.org/api/v1/network/profile?platform=switch' || true
echo "=== 145.241.228.207 TCP connectivity ==="
for p in 80 443 22181; do
  if timeout 5 bash -c "</dev/tcp/145.241.228.207/$p" 2>/dev/null; then echo "$p open"; else echo "$p fail"; fi
done
echo "=== direct TCP 145.241.199.19 ports ==="
for p in 80 443 22181; do
  if timeout 5 bash -c "</dev/tcp/145.241.199.19/$p" 2>/dev/null; then echo "$p open"; else echo "$p fail"; fi
done
echo "=== UDP probes to 145.241.199.19 (no protocol payload) ==="
python3 - <<'PY'
import socket, time
ip='145.241.199.19'
for port in (10025, 33334, 33335):
    s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(3)
    try:
        s.sendto(b'\x00'*64, (ip, port))
        try:
            data, addr = s.recvfrom(2048)
            print(port, 'reply', addr, len(data), data[:32].hex())
        except socket.timeout:
            print(port, 'no reply within 3s')
        except Exception as e:
            print(port, 'recv error', repr(e))
    finally:
        s.close()
PY
echo "=== switch conntrack entries (proc) ==="
grep '192\.168\.10\.214' /proc/net/nf_conntrack 2>/dev/null | head -30 || echo "no switch conntrack entries"
echo "=== neighbour ==="
ip neigh show 192.168.10.214 || true
