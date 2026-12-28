#!/bin/sh
set -e
mkdir -p /opt/zapret2
tar -xzf /tmp/zapret2-v1.0.9.tar.gz -C /opt/zapret2 --strip-components=1
[ -f /opt/zapret2/config ] || cp /opt/zapret2/config.default /opt/zapret2/config
cd /opt/zapret2
sh install_bin.sh
echo "--- binaries ---"
ls -l /opt/zapret2/nfq2 /opt/zapret2/mdig /opt/zapret2/ip2net
echo "--- nfqws2 version ---"
/opt/zapret2/nfq2/nfqws2 --version
echo "--- ipset dir ---"
ls /opt/zapret2/ipset | head -30
