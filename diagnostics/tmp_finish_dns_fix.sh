#!/bin/bash
set -u
echo "=== move dnsmasq backups out of conf-dir ==="
mkdir -p /root/dnsmasq-backups
mv -v /etc/dnsmasq.d/local.conf.bak.* /root/dnsmasq-backups/ 2>/dev/null || true
ls -la /etc/dnsmasq.d
echo "=== dnsmasq config test and restart ==="
dnsmasq --test --conf-dir=/etc/dnsmasq.d,.dpkg-dist,.dpkg-old,.dpkg-new
systemctl restart dnsmasq
sleep 1
systemctl is-active dnsmasq
echo "=== resolv.conf ==="
lsattr /etc/resolv.conf
cat /etc/resolv.conf
echo "=== repeated getent via system resolver ==="
for i in 1 2 3 4 5; do
  t0=$(date +%s%N)
  out=$(timeout 8 getent ahostsv4 openpak.org | awk '{print $1}' | sort -u | tr '\n' ' ')
  rc=$?; t1=$(date +%s%N)
  echo "attempt $i: $(( (t1-t0)/1000000 )) ms rc=$rc -> $out"
done
echo "=== repeated curl timing ==="
for round in 1 2 3; do
  echo "-- round $round --"
  for u in 'https://openpak.org/' 'https://openpak.org/api/v1/network/profile?platform=switch' 'https://openpak.org/api/v1/network/ceiling' 'https://openpak.org/api/v1/network/ca.pem' 'https://hac.lp1.savanna.srv.nintendo.net/top'; do
    printf '%-62s ' "$u"
    curl -k -4 -sS -m 12 -o /dev/null -w 'code=%{http_code} dns=%{time_namelookup} conn=%{time_connect} tls=%{time_appconnect} ttfb=%{time_starttransfer} total=%{time_total} size=%{size_download} ip=%{remote_ip}\n' "$u" || echo "curl_rc=$?"
  done
done
echo "=== dnsmasq queries via 192.168.10.42:53 ==="
python3 - <<'PY'
import socket, struct, time, random
def query(server, name):
    tid = random.randrange(0,65536)
    hdr = struct.pack('!HHHHHH', tid, 0x0100, 1, 0, 0, 0)
    q = b''.join(bytes([len(p)])+p.encode() for p in name.split('.')) + b'\x00' + struct.pack('!HH',1,1)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(6)
    t0=time.monotonic()
    try:
        s.sendto(hdr+q, (server,53)); data,addr=s.recvfrom(512)
        print(f"{name:42s} {time.monotonic()-t0:.3f}s an={struct.unpack('!H',data[6:8])[0]} len={len(data)}")
    except Exception as e:
        print(f"{name:42s} FAIL {time.monotonic()-t0:.3f}s {e!r}")
    finally: s.close()
for name in ['openpak.org','hac.lp1.savanna.srv.nintendo.net','api.accounts.nintendo.com','google.com','ya.ru']:
    query('192.168.10.42', name)
PY
