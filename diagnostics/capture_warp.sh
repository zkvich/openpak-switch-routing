#!/bin/bash
echo "Starting tcpdump on 192.168.10.42..."
tcpdump -i any host 176.97.101.68 or host 145.241.199.19 -w /root/warp_traffic.pcap -c 100 -n
echo "Capture complete"
