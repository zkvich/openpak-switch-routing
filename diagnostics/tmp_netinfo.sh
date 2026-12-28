#!/bin/sh
echo "=== links ==="
ip -br a
echo "=== routes main ==="
ip route show table main
echo "=== rules ==="
ip rule show
echo "=== dnsmasq local.conf ==="
cat /etc/dnsmasq.d/local.conf 2>/dev/null || echo "no local.conf"
echo "=== dnsmasq dir ==="
ls -la /etc/dnsmasq.d/ 2>/dev/null
echo "=== os ==="
cat /etc/os-release | head -4
echo "=== tools ==="
for t in nft iptables ip curl wget lua luajit make gcc; do
  command -v "$t" >/dev/null 2>&1 && echo "$t: $(command -v $t)" || echo "$t: MISSING"
done
echo "=== nft version ==="
nft --version 2>&1
echo "=== nfqueue module ==="
lsmod | grep -E 'nfnetlink_queue|nf_tables|nf_conntrack' | head -10
modprobe -n nfnetlink_queue 2>&1 && echo "nfnetlink_queue module available" || echo "nfnetlink_queue modprobe check failed"
echo "=== listening services / ports 53,2080,10808 ==="
ss -lntup | grep -E ':(53|2080|2081|10808|8787|8200)\b' || true
