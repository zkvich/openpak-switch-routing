#!/bin/bash
set -u
echo "=== ip_forward / rp_filter / conntrack udp ==="
sysctl net.ipv4.ip_forward net.ipv4.conf.all.rp_filter net.ipv4.conf.enp3s0.rp_filter net.netfilter.nf_conntrack_udp_timeout net.netfilter.nf_conntrack_udp_timeout_stream 2>&1 || true
ls /proc/sys/net/netfilter/ | grep -i udp || true
echo "=== iptables nat table ==="
iptables -t nat -S
echo "=== iptables filter table FORWARD ==="
iptables -S FORWARD
echo "=== nft ip nat table ==="
nft list table ip nat 2>&1 | head -200
echo "=== nft ip filter table ==="
nft list table ip filter 2>&1 | head -120
echo "=== route/arp for WAN etc ==="
ip -4 addr show enp3s0
ip route show table all | head -40
echo "=== tcpdump available? ==="
command -v tcpdump conntrack tshark || true
