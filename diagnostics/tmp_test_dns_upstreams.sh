#!/bin/bash
set -u
python3 - <<'PY'
import socket, struct, time, random
def query(server, name, timeout=3):
    tid = random.randrange(0,65536)
    hdr = struct.pack('!HHHHHH', tid, 0x0100, 1, 0, 0, 0)
    q = b''.join(bytes([len(p)])+p.encode() for p in name.split('.')) + b'\x00' + struct.pack('!HH',1,1)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(timeout)
    t0=time.monotonic()
    try:
        s.sendto(hdr+q, (server,53)); data,addr=s.recvfrom(512)
        dt=time.monotonic()-t0
        flags=struct.unpack('!H',data[2:4])[0]; an=struct.unpack('!H',data[6:8])[0]
        print(f"{server:15s} {name:40s} {dt:.3f}s flags=0x{flags:04x} an={an}")
    except Exception as e:
        print(f"{server:15s} {name:40s} FAIL {time.monotonic()-t0:.3f}s {e!r}")
    finally: s.close()
for srv in ['208.67.222.222','208.67.220.220','9.9.9.9','192.168.10.1']:
    for name in ['google.com','openpak.org','hac.lp1.savanna.srv.nintendo.net','api.accounts.nintendo.com']:
        query(srv,name)
PY
echo "=== test paths ==="
curl -4 -sS -m 10 -o /dev/null -w 'https://openpak.org/ test (expect stall/ok): code=%{http_code} dns=%{time_namelookup} total=%{time_total} size=%{size_download}\n' https://openpak.org/ || true
