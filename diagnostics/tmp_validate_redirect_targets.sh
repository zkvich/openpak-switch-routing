#!/bin/bash
set -u
echo "=== service state ==="
systemctl is-active zapret2; systemctl is-enabled zapret2
pgrep -af '/opt/zapret2/nfq2/nfqws2' || true
echo "=== redirected hostnames via 145.241.199.19:443 (with zapret2) ==="
for h in hac.lp1.savanna.srv.nintendo.net web-lp1.share.srv.nintendo.net nncs1-lp1.n.n.srv.nintendo.net nncs2-lp1.n.n.srv.nintendo.net api.accounts.nintendo.com www.ea.com api.minecraftservices.com news-lp1.pokemon-home.com; do
  printf '%-42s ' "$h"
  curl -k -4 -sS -m 12 --connect-timeout 5 --resolve "$h:443:145.241.199.19" -o /tmp/redir-test.out -w 'code=%{http_code} total=%{time_total} size=%{size_download} ip=%{remote_ip}\n' "https://$h/" || echo "curl_rc=$? size=$(stat -c %s /tmp/redir-test.out 2>/dev/null || echo 0)"
done
echo "=== sanity: check OpenPak profile JSON server + rule families ==="
curl -4 -sS -m 12 'https://openpak.org/api/v1/network/profile?platform=switch' -o /tmp/op_profile2.json && python3 - <<'PY'
import json
d=json.load(open('/tmp/op_profile2.json'))
print('server:', d.get('server'))
print('suffixes:', len(d.get('redirect',{}).get('suffixes',[])), 'exact:', len(d.get('redirect',{}).get('exact',[])), 'overrides:', len(d.get('redirect',{}).get('overrides',{})))
print('suffix list:', ', '.join(d.get('redirect',{}).get('suffixes',[])))
print('new/CNAME keys:', [k for k in d.get('redirect',{}).keys()])
PY
echo "=== hostlist lines not in profile (manual additions) ==="
python3 - <<'PY'
import json
d=json.load(open('/tmp/op_profile2.json'))
r=d.get('redirect',{})
prof=set(['openpak.org'])
for s in r.get('suffixes',[]): prof.add(s.lstrip('.').lower())
for e in r.get('exact',[]): prof.add(e.lower())
for k in r.get('overrides',{}): prof.add(k.lstrip('*.').lower())
hosts=[l.strip().lower() for l in open('/opt/zapret2/ipset/zapret-hosts-user.txt') if l.strip() and not l.startswith('#')]
print('hostlist:',len(hosts),'profile:',len(prof))
print('manual extra:', [h for h in hosts if h not in prof])
print('profile missing from hostlist:', sorted(prof-set(hosts)))
PY
echo "=== switch presence ==="
ping -c 1 -W 1 192.168.10.214 >/dev/null 2>&1 && echo "192.168.10.214 ping OK" || echo "192.168.10.214 offline"
ip neigh show | grep -E '192\.168\.10\.214\b' || true
