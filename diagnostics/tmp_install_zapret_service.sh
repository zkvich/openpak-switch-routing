#!/bin/bash
set -e
cp /opt/zapret2/init.d/systemd/zapret2.service /etc/systemd/system/zapret2.service
systemctl daemon-reload
systemctl enable zapret2
# Stop the manually started daemon before handing over to systemd, if present.
/opt/zapret2/init.d/sysv/zapret2 stop >/tmp/zapret2_stop.log 2>&1 < /dev/null || true
sleep 1
systemctl restart zapret2
sleep 2
echo "--- unit files ---"
systemctl is-enabled zapret2
systemctl is-active zapret2
echo "--- status ---"
systemctl status zapret2 --no-pager -l | head -30
echo "--- process ---"
pgrep -af '/opt/zapret2/nfq2/nfqws2' || true
echo "--- nft table present ---"
nft list tables | grep -i zapret || true
echo "--- journal tail ---"
journalctl -u zapret2 -n 30 --no-pager || true
