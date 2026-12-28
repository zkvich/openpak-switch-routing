#!/bin/bash
set -u

echo "=== zapret2 nft UDP-related rules ==="
nft list table inet zapret2 2>/dev/null | grep -nE 'udp|l4proto|queue|dport|sport' || echo "(no matching rules)"
echo "=== nfqws2 process ==="
pgrep -af nfqws2 || echo "no nfqws2"
echo "=== UDP tests (gateway source, via upstream router) ==="
python3 - <<'PY'
import socket, struct, os, random, select, time

def stun(host, port, bind=None, timeout=4):
    try:
        infos = socket.getaddrinfo(host, port, socket.AF_INET, socket.SOCK_DGRAM)
        ip = infos[0][4][0]
    except Exception as e:
        return f"resolve FAIL {e}"
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(timeout)
    if bind:
        s.bind((bind, 0))
    txid = os.urandom(12)
    req = struct.pack('!HHI12s', 0x0001, 0, 0x2112A442, txid)
    t0 = time.monotonic()
    try:
        s.sendto(req, (ip, port))
        data, addr = s.recvfrom(512)
        dt = (time.monotonic() - t0) * 1000
        if len(data) < 20:
            return f"{host}({ip}:{port}) short reply {len(data)}b"
        rtype, rlen, magic = struct.unpack('!HHI', data[:8])
        out = f"{host}->{ip}:{port} type=0x{rtype:04x} reply_from={addr[0]}:{addr[1]} {dt:.0f}ms"
        i = 20
        while i + 4 <= len(data):
            at, al = struct.unpack('!HH', data[i:i+4]); val = data[i+4:i+4+al]
            if at == 0x0020 and al >= 8:
                xport = struct.unpack('!H', val[2:4])[0] ^ 0x2112
                xip = struct.unpack('!I', val[4:8])[0] ^ 0x2112A442
                out += f" XOR-MAPPED={socket.inet_ntoa(struct.pack('!I', xip))}:{xport}"
            elif at == 0x0001 and al >= 8:
                p = struct.unpack('!H', val[2:4])[0]; a = socket.inet_ntoa(val[4:8])
                out += f" MAPPED={a}:{p}"
            i += 4 + al + ((4 - al % 4) % 4)
        return out
    except Exception as e:
        return f"{host}->{ip}:{port} FAIL {type(e).__name__}"
    finally:
        s.close()

def dns_q(server, name='openpak.org', timeout=3):
    # minimal A query
    tid = random.randint(0, 65535)
    q = struct.pack('!HHHHHH', tid, 0x0100, 1, 0, 0, 0) + b''.join(bytes([len(p)])+p.encode() for p in name.split('.')) + b'\x00' + struct.pack('!HH', 1, 1)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(timeout)
    t0 = time.monotonic()
    try:
        s.sendto(q, (server, 53)); d, a = s.recvfrom(512)
        dt = (time.monotonic()-t0)*1000
        ancount = struct.unpack('!H', d[6:8])[0]
        return f"{server}:53 -> {len(d)}b ancount={ancount} {dt:.0f}ms"
    except Exception as e:
        return f"{server}:53 FAIL {type(e).__name__}"
    finally:
        s.close()

def nncs():
    local = socket.inet_aton(socket.gethostbyname(socket.gethostname())) if False else socket.inet_aton('192.168.10.42')
    li = struct.unpack('!I', local)[0]
    for ip, port in [('145.241.199.19',10025),('145.241.199.19',10125),('145.241.228.207',10025),('145.241.228.207',10125)]:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
        t0 = time.monotonic()
        try:
            sp = s.getsockname()[1]
            s.sendto(struct.pack('!IIII', 1, sp, li, li), (ip, port))
            d, a = s.recvfrom(64)
            rt, ep, ei, sl = struct.unpack('!IIII', d[:16])
            print(f"  nncs {ip}:{port} -> {socket.inet_ntoa(struct.pack('!I',ei))}:{ep} in {(time.monotonic()-t0)*1000:.0f}ms")
        except Exception as e:
            print(f"  nncs {ip}:{port} FAIL {type(e).__name__}")
        finally:
            s.close()

print("-- DNS via local resolvers --")
for srv in ('192.168.10.42','192.168.10.1','9.9.9.9','1.1.1.1'):
    print(" ", dns_q(srv))
print("-- public STUN --")
print(" ", stun('stun.l.google.com', 19302))
print(" ", stun('stun.cloudflare.com', 3478))
print("-- nncs UDP --")
nncs()
PY
echo "=== simulated Switch source 192.168.10.252 (no gateway SNAT, like Switch .214) ==="
TESTIP=192.168.10.252
cleanup() {
  iptables -t nat -D POSTROUTING -s "$TESTIP/32" -o enp3s0 -j RETURN 2>/dev/null || true
  ip addr del "$TESTIP/32" dev enp3s0 2>/dev/null || true
  echo "  cleanup done"
}
trap cleanup EXIT
if ip -4 addr show | grep -q "inet $TESTIP/"; then echo "test IP in use; skip"; exit 1; fi
ip addr add "$TESTIP/32" dev enp3s0
iptables -t nat -I POSTROUTING 1 -s "$TESTIP/32" -o enp3s0 -j RETURN
TESTIP="$TESTIP" python3 - <<'PY'
import socket, struct, os, time, os as _os
TESTIP=_os.environ['TESTIP']
def stun(host, port, timeout=4):
    ip = socket.getaddrinfo(host, port, socket.AF_INET, socket.SOCK_DGRAM)[0][4][0]
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(timeout); s.bind((TESTIP, 0))
    tx = os.urandom(12)
    req = struct.pack('!HHI12s', 1, 0, 0x2112A442, tx)
    t0=time.monotonic()
    try:
        s.sendto(req,(ip,port)); d,a=s.recvfrom(512)
        dt=(time.monotonic()-t0)*1000
        i=20; out=f"{host} from {TESTIP}:{s.getsockname()[1]} -> reply from {a[0]}:{a[1]} {dt:.0f}ms"
        while i+4<=len(d):
            at,al=struct.unpack('!HH',d[i:i+4]); val=d[i+4:i+4+al]
            if at==0x0020 and al>=8:
                xp=struct.unpack('!H',val[2:4])[0]^0x2112; xi=struct.unpack('!I',val[4:8])[0]^0x2112A442
                out+=f" XOR-MAPPED={socket.inet_ntoa(struct.pack('!I',xi))}:{xp}"
            elif at==0x0001 and al>=8:
                out+=f" MAPPED={socket.inet_ntoa(val[4:8])}:{struct.unpack('!H',val[2:4])[0]}"
            i+=4+al+((4-al%4)%4)
        return out
    except Exception as e:
        return f"{host} FAIL {type(e).__name__}"
    finally: s.close()
print(" ", stun('stun.l.google.com',19302))
print(" ", stun('stun.cloudflare.com',3478))
li=struct.unpack('!I',socket.inet_aton(TESTIP))[0]
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.settimeout(3); s.bind((TESTIP,0))
sp=s.getsockname()[1]
for ip,port in [('145.241.199.19',10025),('145.241.199.19',10125),('145.241.228.207',10025),('145.241.228.207',10125)]:
    t0=time.monotonic()
    try:
        s.sendto(struct.pack('!IIII',1,sp,li,li),(ip,port)); d,a=s.recvfrom(64)
        rt,ep,ei,sl=struct.unpack('!IIII',d[:16])
        print(f"  nncs {ip}:{port} srcport={sp} -> {socket.inet_ntoa(struct.pack('!I',ei))}:{ep} in {(time.monotonic()-t0)*1000:.0f}ms")
    except Exception as e:
        print(f"  nncs {ip}:{port} srcport={sp} FAIL {type(e).__name__}")
s.close()
PY
