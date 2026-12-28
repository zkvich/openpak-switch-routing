#!/bin/sh
echo "killing blockcheck2..."
pkill -INT -f 'blockcheck2\.sh' 2>/dev/null || true
sleep 4
pkill -TERM -f 'blockcheck2\.sh' 2>/dev/null || true
pkill -TERM -f '/opt/zapret2/nfq2/nfqws2' 2>/dev/null || true
sleep 1
pgrep -af 'blockcheck2|/opt/zapret2/nfq2/nfqws2' || echo "no blockcheck/nfqws2 processes"
echo "--- nft tables ---"
nft list tables | grep -i blockcheck || echo "no blockcheck nft table"
echo "--- user chains ---"
iptables -S 2>/dev/null | grep -i blockcheck || echo "no blockcheck iptables chains"
