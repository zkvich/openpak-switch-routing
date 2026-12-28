#!/bin/bash
set -u
echo "=== /etc/hosts ==="
cat /etc/hosts
echo "=== iptables nat rules mentioning 145.241 or dport 53 ==="
iptables -t nat -S 2>/dev/null | grep -E '145\.241|dport 53' || echo "none"
echo "=== nft ruleset matches (145.241 or dport 53) ==="
nft list ruleset 2>/dev/null | grep -nE '145\.241|dport 53' | head -20 || echo "none"
echo "=== dnsmasq log: recent nintendo/openpak/nncs queries ==="
grep -iE 'openpak|savanna|nncs|nintendo' /var/log/dnsmasq.log 2>/dev/null | tail -20 || echo "no matches"
echo "=== dnsmasq log tail ==="
tail -15 /var/log/dnsmasq.log 2>/dev/null || true
echo "=== who queries dnsmasq: recent client IPs ==="
grep -oE 'from [0-9.]+' /var/log/dnsmasq.log 2>/dev/null | sort | uniq -c | sort -rn | head -15 || true
echo "=== firewall INPUT/FORWARD policy ==="
iptables -S INPUT 2>/dev/null | head -20
iptables -S FORWARD 2>/dev/null | head -30
echo "=== nft inet zapret2 forward hooks (how Switch tcp443 is queued) ==="
nft list table inet zapret2 2>/dev/null | sed -n '/chain forward/,/^	}/p' | head -80
