#!/bin/bash
set -u
echo "=== dnsmasq config files ==="
ls -la /etc/dnsmasq.conf /etc/dnsmasq.d/ 2>&1
echo "--- /etc/dnsmasq.d/* (non-comment) ---"
for f in /etc/dnsmasq.d/*; do
  [ -f "$f" ] || continue
  echo "### $f"
  grep -Ev '^\s*(#|$)' "$f" | head -100
done
echo "=== dnsmasq listening / processes ==="
ss -lunp | grep -E ':53\b' || true
ps -eo pid,args | grep -E '[d]nsmasq' || true
echo "=== resolution via local dnsmasq (127.0.0.1 / 192.168.10.42) ==="
for h in openpak.org hac.lp1.savanna.srv.nintendo.net nncs1-lp1.n.n.srv.nintendo.net nncs2-lp1.n.n.srv.nintendo.net savanna.srv.nintendo.net api.accounts.nintendo.com; do
  printf '%-45s ' "$h"
  getent ahostsv4 "$h" | awk '{print $1}' | sort -u | tr '\n' ' '; echo
done
echo "=== direct queries to dnsmasq with dig/nslookup (if present) ==="
command -v dig nslookup host || true
for h in openpak.org nncs1-lp1.n.n.srv.nintendo.net nncs2-lp1.n.n.srv.nintendo.net; do
  if command -v dig >/dev/null 2>&1; then dig +short +time=2 +tries=1 @127.0.0.1 "$h" A; fi
done
echo "=== dnsmasq upstream resolv ==="
cat /etc/resolv.conf
