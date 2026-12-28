#!/bin/bash
set -e
python3 - <<'PY'
import json
d=json.load(open('/tmp/op_profile.json'))
r=d.get('redirect',{})
hosts=['openpak.org']
for s in r.get('suffixes',[]):
    hosts.append(s.lstrip('.'))
for e in r.get('exact',[]):
    hosts.append(e)
for k in r.get('overrides',{}).keys():
    hosts.append(k)
# Explicit names useful for diagnostics / directly observed Switch endpoints.
hosts += [
  'savanna.srv.nintendo.net',
  'web-lp1.share.srv.nintendo.net',
  'nncs2-lp1.n.n.srv.nintendo.net',
]
seen=set(); out=[]
for h in hosts:
    h=h.strip().lower()
    if h and h not in seen:
        seen.add(h); out.append(h)
open('/opt/zapret2/ipset/zapret-hosts-user.txt','w').write('\n'.join(out)+'\n')
print('wrote %d hosts to /opt/zapret2/ipset/zapret-hosts-user.txt' % len(out))
print('first 30:', ', '.join(out[:30]))
PY
systemctl restart zapret2
sleep 2
echo "--- service ---"
systemctl is-active zapret2
systemctl is-enabled zapret2
echo "--- process ---"
pgrep -af '/opt/zapret2/nfq2/nfqws2' || true
echo "--- hostlist lines ---"
wc -l /opt/zapret2/ipset/zapret-hosts-user.txt
