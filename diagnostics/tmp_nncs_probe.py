#!/usr/bin/env python3
import socket, struct, time, ipaddress

SERVERS = [
    ('nncs1', '145.241.199.19', 10025),
    ('nncs1', '145.241.199.19', 10125),
    ('nncs2', '145.241.228.207', 10025),
    ('nncs2', '145.241.228.207', 10125),
]
LOCAL_IP = '192.168.10.42'
LOCAL_INT = int(ipaddress.IPv4Address(LOCAL_IP))

def probe(name, ip, port, typ, sock=None, timeout=3.0, local_port=None):
    own = sock is None
    if own:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        if local_port:
            sock.bind(('0.0.0.0', local_port))
        sock.settimeout(timeout)
    src_port = sock.getsockname()[1]
    msg = struct.pack('!IIII', typ, src_port, LOCAL_INT, LOCAL_INT)
    t0 = time.monotonic()
    try:
        sock.sendto(msg, (ip, port))
        data, addr = sock.recvfrom(512)
        dt = time.monotonic() - t0
        if len(data) >= 16:
            rtype, ext_port, ext_ip, srv_local = struct.unpack('!IIII', data[:16])
            print(f"{name} {ip}:{port} type={typ} srcport={src_port} -> reply from {addr[0]}:{addr[1]} in {dt*1000:.1f}ms rtype={rtype} ext={socket.inet_ntoa(struct.pack('!I',ext_ip))}:{ext_port} srvlocal={socket.inet_ntoa(struct.pack('!I',srv_local))} rawlen={len(data)}")
        else:
            print(f"{name} {ip}:{port} type={typ} -> short reply {len(data)} from {addr} raw={data.hex()}")
    except Exception as e:
        dt = time.monotonic() - t0
        print(f"{name} {ip}:{port} type={typ} srcport={src_port} -> FAIL {type(e).__name__} after {dt*1000:.1f}ms")
    finally:
        if own:
            sock.close()

print("=== Type 1 probes to each server/port (new socket each) ===")
for name, ip, port in SERVERS:
    probe(name, ip, port, 1)

print("=== Same socket: type 1 to each server/port (mapping consistency) ===")
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(3.0)
for name, ip, port in SERVERS:
    probe(name, ip, port, 1, sock=s, local_port=45678)
s.close()

print("=== Type 4 / 5 mapping probes, same socket to nncs1 10025 & 10125 ===")
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(3.0)
s.bind(('0.0.0.0', 45679))
for typ in (4, 5):
    for name, ip, port in SERVERS[:2]:
        probe(name, ip, port, typ, sock=s)
s.close()

print("=== Type 2 filtering probe to nncs1 10025 (expect reply from different server/port) ===")
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(4.0)
s.bind(('0.0.0.0', 45680))
for name, ip, port in [(SERVERS[0][0], SERVERS[0][1], SERVERS[0][2]), (SERVERS[2][0], SERVERS[2][1], SERVERS[2][2])]:
    probe(name, ip, port, 2, sock=s, timeout=4.0)
s.close()

print("=== Type 3 alternate-port probes ===")
for name, ip, port in SERVERS:
    probe(name, ip, port, 3)

print("=== Type 101+101 for openpak/switch ===")
for name, ip, port in SERVERS:
    probe(name, ip, port, 101)
