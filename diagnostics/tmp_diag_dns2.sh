#!/bin/bash
set -u
echo "=== /etc/resolv.conf metadata ==="
ls -l /etc/resolv.conf
readlink -f /etc/resolv.conf || true
head -20 /etc/resolv.conf
echo "=== /run/dnsmasq/resolv.conf ==="
ls -l /run/dnsmasq/resolv.conf 2>&1 || true
cat /run/dnsmasq/resolv.conf 2>&1 || true
echo "=== dnsmasq configs ==="
grep -RnvE '^\s*(#|$)' /etc/dnsmasq.conf /etc/dnsmasq.d 2>/dev/null | head -80 || true
echo "=== dnsmasq unit ==="
systemctl status dnsmasq --no-pager -l | head -20 || true
systemctl cat dnsmasq 2>/dev/null | head -60 || true
echo "=== who manages resolv.conf ==="
dpkg -l | grep -E 'resolvconf|openresolv|systemd-resolved|dnsmasq|isc-dhcp|network-manager' || true
grep -RnlE 'nameserver 8\.8\.8\.8|8\.8\.8\.8' /etc/dhcp /etc/network /etc/NetworkManager /etc/resolvconf /etc/systemd 2>/dev/null | head -30 || true
echo "=== dnsmasq query timing via 192.168.10.42:53 ==="
python3 - <<'PY'
import socket, struct, time, random
def query(server, name):
    tid = random.randrange(0,65536)
    hdr = struct.pack('!HHHHHH', tid, 0x0100, 1, 0, 0, 0)
    q = b''.join(bytes([len(p)])+p.encode() for p in name.split('.')) + b'\x00' + struct.pack('!HH',1,1)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(8)
    t0=time.monotonic()
    try:
        s.sendto(hdr+q, (server,53)); data,addr=s.recvfrom(512)
        print(f"{server}:{name:42s} {time.monotonic()-t0:.3f}s an={struct.unpack('!H',data[6:8])[0]} len={len(data)}")
    except Exception as e:
        print(f"{server}:{name:42s} FAIL {time.monotonic()-t0:.3f}s {e!r}")
    finally: s.close()
for name in ['openpak.org','hac.lp1.savanna.srv.nintendo.net','api.accounts.nintendo.com','google.com','ya.ru']:
    query('192.168.10.42', name)
PY
