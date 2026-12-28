#!/bin/bash
set -u
echo "=== resolv.conf ==="
cat /etc/resolv.conf
echo "=== resolved ==="
systemctl is-active systemd-resolved 2>&1 || true
resolvectl status 2>&1 | head -40 || true
echo "=== port 53 listeners / dns procs ==="
ss -lntup 2>/dev/null | grep -E ':53\b' || true
ps -ef | grep -Ei 'dnsmasq|unbound|named|adguard|pihole|coredns|smartdns|mosdns' | grep -v grep || true
echo "=== ping nameservers ==="
for ip in 8.8.8.8 9.9.9.9 1.1.1.1 192.168.10.1; do
  printf '%-15s ' "$ip"
  ping -c 2 -W 1 "$ip" 2>&1 | tail -2 | tr '\n' ' '; echo
done
echo "=== direct UDP DNS query timing per server ==="
python3 - <<'PY'
import socket, struct, time, random
def query(server, name='openpak.org', timeout=3):
    tid = random.randrange(0,65536)
    hdr = struct.pack('!HHHHHH', tid, 0x0100, 1, 0, 0, 0)
    q = b''.join(bytes([len(p)])+p.encode() for p in name.split('.')) + b'\x00' + struct.pack('!HH',1,1)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(timeout)
    t0=time.monotonic()
    try:
        s.sendto(hdr+q, (server,53))
        data, addr = s.recvfrom(512)
        dt=time.monotonic()-t0
        flags = struct.unpack('!H', data[2:4])[0]
        an = struct.unpack('!H', data[6:8])[0]
        print(f"{server:15s} reply from {addr[0]} in {dt:.3f}s flags=0x{flags:04x} answers={an} len={len(data)}")
    except Exception as e:
        dt=time.monotonic()-t0
        print(f"{server:15s} FAIL after {dt:.3f}s: {e!r}")
    finally:
        s.close()
for srv in ['8.8.8.8','9.9.9.9','1.1.1.1','192.168.10.1']:
    for i in range(2):
        query(srv)
PY
echo "=== getent timing (5x openpak.org) ==="
for i in 1 2 3 4 5; do
  t0=$(date +%s%N)
  out=$(timeout 8 getent ahostsv4 openpak.org | awk '{print $1}' | sort -u | tr '\n' ' ')
  rc=$?
  t1=$(date +%s%N)
  echo "attempt $i: $(( (t1-t0)/1000000 )) ms rc=$rc -> $out"
done
echo "=== nft tables / DNS redirect rules ==="
nft list tables 2>/dev/null || true
nft list ruleset 2>/dev/null | grep -nE 'dport (53|5353)|redirect|dnat|tproxy' | head -30 || true
echo "=== iptables nat DNS ==="
iptables -t nat -S 2>/dev/null | grep -E '53|REDIRECT|DNAT' | head -20 || true
echo "=== NetworkManager connection dns ==="
grep -RnE '^dns=|^ignore-auto-dns' /etc/NetworkManager/system-connections/ /etc/network/interfaces* 2>/dev/null | head -20 || true
