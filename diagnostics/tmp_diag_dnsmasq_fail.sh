#!/bin/bash
set -u
echo "=== systemd-helper checkconfig xtrace ==="
bash -x /usr/share/dnsmasq/systemd-helper checkconfig 2>&1 | tail -60
echo "rc=${PIPESTATUS[0]}"
echo "=== direct dnsmasq config test ==="
dnsmasq --test --conf-dir=/etc/dnsmasq.d,.dpkg-dist,.dpkg-old,.dpkg-new 2>&1; echo "rc=$?"
echo "=== files in dnsmasq.d ==="
ls -la /etc/dnsmasq.d
echo "=== helper script ==="
sed -n '1,160p' /usr/share/dnsmasq/systemd-helper
