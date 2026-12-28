#!/bin/bash
set -u
TESTIP=192.168.10.252
echo "=== ensure test IP free ==="
ping -c 1 -W 1 "$TESTIP" >/dev/null 2>&1 && { echo "$TESTIP responds to ping; abort"; exit 1; } || echo "$TESTIP no ping reply"
ip neigh show "$TESTIP" || true
if ip -4 addr show | grep -q "inet $TESTIP/"; then echo "already configured; abort"; exit 1; fi
cleanup() {
  iptables -t nat -D POSTROUTING -s "$TESTIP/32" -o enp3s0 -j RETURN 2>/dev/null || true
  ip addr del "$TESTIP/32" dev enp3s0 2>/dev/null || true
  echo "=== cleanup ==="
  ip -4 addr show enp3s0 | grep -E 'inet ' || true
  iptables -t nat -S POSTROUTING | grep -F "$TESTIP" || echo "test NAT rule gone"
}
trap cleanup EXIT
echo "=== add test IP + bypass gateway SNAT (simulates Switch source .214 direct path) ==="
ip addr add "$TESTIP/32" dev enp3s0
iptables -t nat -I POSTROUTING 1 -s "$TESTIP/32" -o enp3s0 -j RETURN
ip -4 addr show enp3s0 | grep -E 'inet '
iptables -t nat -S POSTROUTING | head -4
echo "=== run UN-NATed nncs probes ==="
TESTIP="$TESTIP" python3 - <<'PY'
import os, socket, struct, time, ipaddress
TESTIP = os.environ['TESTIP']
SERVERS = [
    ('nncs1', '145.241.199.19', 10025),
    ('nncs1', '145.241.199.19', 10125),
    ('nncs2', '145.241.228.207', 10025),
    ('nncs2', '145.241.228.207', 10125),
]
LOCAL_INT = int(ipaddress.IPv4Address(TESTIP))

def mksock(port, timeout=3.0):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(timeout)
    s.bind((TESTIP, port))
    return s

def probe(name, ip, port, typ, sock=None, timeout=3.0, portnum=None):
    own = sock is None
    if own:
        sock = mksock(portnum or 0, timeout)
    src_port = sock.getsockname()[1]
    msg = struct.pack('!IIII', typ, src_port, LOCAL_INT, LOCAL_INT)
    t0 = time.monotonic()
    try:
        sock.sendto(msg, (ip, port))
        data, addr = sock.recvfrom(512)
        dt = time.monotonic() - t0
        rtype, ext_port, ext_ip, srv_local = struct.unpack('!IIII', data[:16])
        print(f"{name} {ip}:{port} type={typ} src={TESTIP}:{src_port} -> reply from {addr[0]}:{addr[1]} in {dt*1000:.1f}ms ext={socket.inet_ntoa(struct.pack('!I',ext_ip))}:{ext_port}")
        return (addr, rtype, ext_port, ext_ip)
    except Exception as e:
        dt = time.monotonic() - t0
        print(f"{name} {ip}:{port} type={typ} src={TESTIP}:{src_port} -> FAIL {type(e).__name__} after {dt*1000:.1f}ms")
    finally:
        if own:
            sock.close()

print("=== type 1, new socket each ===")
for name, ip, port in SERVERS:
    probe(name, ip, port, 1, portnum=41001)

print("=== same socket, type 1 to all four ===")
s = mksock(41002)
for name, ip, port in SERVERS:
    probe(name, ip, port, 1, sock=s)
s.close()

print("=== type 4/5 mapping, same socket ===")
s = mksock(41003)
for typ in (4, 5):
    for name, ip, port in SERVERS:
        probe(name, ip, port, typ, sock=s)
s.close()

print("=== type 2 filtering (reply from other server/random port) ===")
s = mksock(41004, timeout=4.0)
for name, ip, port in SERVERS:
    probe(name, ip, port, 2, sock=s, timeout=4.0)
s.close()

print("=== type 3 filtering (reply from same server/random port) ===")
s = mksock(41005, timeout=4.0)
for name, ip, port in SERVERS:
    probe(name, ip, port, 3, sock=s, timeout=4.0)
s.close()
PY
