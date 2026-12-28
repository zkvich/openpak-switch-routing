#!/bin/bash
set -u
echo "=== date / uptime ==="
date
uptime
echo "=== service ==="
systemctl is-enabled zapret2; systemctl is-active zapret2
systemctl show zapret2 -p MainPID -p ActiveEnterTimestamp -p NRestarts
pgrep -af '/opt/zapret2/nfq2/nfqws2' || true
echo "=== nft counters/rules ==="
nft list table inet zapret2 | sed -n '1,140p'
echo "=== hostlist count ==="
wc -l /opt/zapret2/ipset/zapret-hosts-user.txt
echo "=== nfqws log (journal) ==="
journalctl -u zapret2 -n 12 --no-pager | tail -12
echo "=== curl timing breakdown =="
for spec in \
  "openpak.org|https://openpak.org/" \
  "openpak.org|https://openpak.org/api/v1/network/profile?platform=switch" \
  "openpak.org|https://openpak.org/api/v1/network/ceiling" \
  "openpak.org|https://openpak.org/api/v1/network/ca.pem" \
  "savanna|https://hac.lp1.savanna.srv.nintendo.net/top" \
  "nintendo|https://api.accounts.nintendo.com/" ; do
  name=${spec%%|*}; url=${spec#*|}
  printf '%-11s %-62s ' "$name" "$url"
  curl -4 -sS -m 12 -o /dev/null -w 'code=%{http_code} dns=%{time_namelookup} conn=%{time_connect} tls=%{time_appconnect} ttfb=%{time_starttransfer} total=%{time_total} size=%{size_download} ip=%{remote_ip}\n' "$url" || echo " curl_rc=$?"
done
echo "=== DNS timing with and without +trace-ish ==="
for n in openpak.org hac.lp1.savanna.srv.nintendo.net api.accounts.nintendo.com; do
  printf '%-40s ' "$n"
  /usr/bin/time -f 'real=%e' getent ahostsv4 "$n" 2>&1 | awk 'NR==1{printf "%s ",$1} END{print}' | tr '\n' ' '; echo
done
echo "=== switch presence ==="
ip neigh show | grep -E '192\.168\.10\.(214|1)\b' || true
for ip in 192.168.10.214; do
  ping -c 2 -W 1 "$ip" >/dev/null 2>&1 && echo "$ip ping OK" || echo "$ip ping fail"
done
ip neigh show | awk '$1 ~ /^192\.168\.10\./ {print}' | head -30
echo "=== conntrack http/https recent ==="
grep -E 'dport=(80|443|10025|33334|33335)\b' /proc/net/nf_conntrack 2>/dev/null | tail -20 || true
