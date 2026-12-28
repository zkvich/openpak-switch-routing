#!/bin/bash
set -e
STAMP=$(date +%Y%m%d-%H%M%S)
if [ ! -f /opt/zapret2/config.orig ]; then
  cp -a /opt/zapret2/config /opt/zapret2/config.orig
fi
cp -a /opt/zapret2/config.orig /opt/zapret2/config
cat /tmp/zapret2_overrides.conf >> /opt/zapret2/config
cp /tmp/zapret2_hosts-user.txt /opt/zapret2/ipset/zapret-hosts-user.txt
echo "config updated at $STAMP; hostlist:"
cat /opt/zapret2/ipset/zapret-hosts-user.txt
echo '--- stop any old zapret2 ---'
/opt/zapret2/init.d/sysv/zapret2 stop 2>&1 || true
sleep 1
echo '--- start zapret2 ---'
/opt/zapret2/init.d/sysv/zapret2 start 2>&1
sleep 1
echo '--- process ---'
pgrep -af '/opt/zapret2/nfq2/nfqws2' || true
echo '--- nft table summary ---'
nft list table inet zapret2 2>&1 | head -100
