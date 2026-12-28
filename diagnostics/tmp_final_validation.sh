#!/bin/bash
set -u
echo "=== services ==="
for s in zapret2 dnsmasq awg-quick@awg0 xray openpak-routing awg-panel xray-panel; do
  printf '%-22s enabled=%-10s active=%s\n' "$s" "$(systemctl is-enabled "$s" 2>/dev/null || true)" "$(systemctl is-active "$s" 2>/dev/null || true)"
done
echo "=== uptime ==="
uptime
echo "=== live profile + hostlist coverage ==="
curl -4 -sS -m 15 'https://openpak.org/api/v1/network/profile?platform=switch' -o /tmp/op_profile_live.json && echo "profile fetched" || { echo "profile fetch FAILED"; exit 1; }
python3 - <<'PY'
import json
d=json.load(open('/tmp/op_profile_live.json'))
r=d.get('redirect',{})
need={'openpak.org','savanna.srv.nintendo.net'}
for s in r.get('suffixes',[]): need.add(s.lstrip('.').lower())
for e in r.get('exact',[]): need.add(e.lower())
for k in r.get('overrides',{}): need.add(k.lower())
have={l.strip().lower() for l in open('/opt/zapret2/ipset/zapret-hosts-user.txt') if l.strip()}
missing=sorted(need-have)
print(f"profile server={d.get('server')} suffixes={len(r.get('suffixes',[]))} exact={len(r.get('exact',[]))} overrides={r.get('overrides')}")
print(f"hostlist lines={len(have)} required={len(need)} missing={missing if missing else 'NONE'}")
PY
echo "=== HTTPS via zapret2 ==="
for u in 'https://openpak.org/' 'https://openpak.org/api/v1/network/profile?platform=switch' 'https://openpak.org/api/v1/network/ceiling' 'https://openpak.org/api/v1/network/ca.pem'; do
  printf '%-64s ' "$u"
  curl -4 -sS -m 12 -o /dev/null -w 'code=%{http_code} total=%{time_total} size=%{size_download}\n' "$u" || echo "curl_rc=$?"
done
for h in 'hac.lp1.savanna.srv.nintendo.net' 'web-lp1.share.srv.nintendo.net'; do
  printf '%-40s ' "$h"
  curl -k -4 -sS -m 12 --resolve "$h:443:145.241.199.19" -o /dev/null -w 'code=%{http_code} total=%{time_total} size=%{size_download}\n' "https://$h/top" || echo "curl_rc=$?"
done
echo "=== nncs mapping check (source 192.168.10.42, direct) ==="
python3 - <<'PY'
import socket, struct, time, ipaddress
SERVERS=[('nncs1','145.241.199.19',10025),('nncs1','145.241.199.19',10125),('nncs2','145.241.228.207',10025),('nncs2','145.241.228.207',10125)]
LOCAL=int(ipaddress.IPv4Address('192.168.10.42'))
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.settimeout(3); s.bind(('0.0.0.0',45681))
for typ in (1,4):
    for name,ip,port in SERVERS:
        msg=struct.pack('!IIII',typ,s.getsockname()[1],LOCAL,LOCAL)
        t=time.monotonic()
        try:
            s.sendto(msg,(ip,port)); data,addr=s.recvfrom(512)
            rt,ep,ei,sl=struct.unpack('!IIII',data[:16])
            print(f"type={typ} {name} {ip}:{port} -> {socket.inet_ntoa(struct.pack('!I',ei))}:{ep} in {(time.monotonic()-t)*1000:.0f}ms")
        except Exception as e:
            print(f"type={typ} {name} {ip}:{port} -> FAIL {type(e).__name__}")
s.close()
PY
echo "=== Switch 192.168.10.214 ==="
ping -c 2 -W 1 192.168.10.214 >/dev/null 2>&1 && echo "ONLINE" || echo "OFFLINE (no ping)"
ip neigh show 192.168.10.214 || true
