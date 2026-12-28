#!/bin/bash
set -u
echo "--- tools ---"
command -v nmap arp-scan || true
echo "--- sweep ---"
for i in $(seq 2 254); do
    ping -c 1 -W 1 192.168.10."$i" >/dev/null 2>&1 &
done
wait
echo "--- neighbours ---"
ip neigh show dev enp3s0 | sort -t. -k4,4n
