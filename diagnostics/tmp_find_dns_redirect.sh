#!/bin/bash
set -u
echo "=== grep 145.241 across /etc /opt /usr/local /root (config-ish, skip big/cache) ==="
grep -rIl --exclude-dir=.git --exclude='*.pak' --exclude='*.json' --exclude='*.log' '145\.241\.' /etc /opt /usr/local /root 2>/dev/null | head -80
echo "=== /etc/hosts ==="
cat /etc/hosts
echo "=== dnsmasq log tail for nintendo/openpak/nncs queries ==="
grep -iE 'openpak|savanna|nncs|nintendo' /var/log/dnsmasq.log 2>/dev/null | tail -30 || echo "no dnsmasq log matches"
echo "=== any other listener on :53 / :5353 ==="
ss -lunp | head -40
echo "=== docker containers / published ports ==="
docker ps --format '{{.Names}}\t{{.Image}}\t{{.Ports}}' 2>/dev/null | head -40 || true
echo "=== nft dnat/prerouting rules mentioning 145 or dns 53 ==="
nft list ruleset 2>/dev/null | grep -nE '145\.241|dport 53|:53' | head -30 || true
iptables -t nat -S 2>/dev/null | grep -E '145\.241|dport 53' | head -20 || true
echo "=== dhcp leases / dnsmasq dhcp config ==="
grep -rEv '^\s*(#|$)' /etc/dnsmasq.conf 2>/dev/null | head -40
ls -la /var/lib/misc/dnsmasq.leases 2>/dev/null && cat /var/lib/misc/dnsmasq.leases 2>/dev/null | head -30 || true
