#!/bin/bash
set -u
ls -la /etc/resolv.conf*
lsattr /etc/resolv.conf 2>&1 || true
stat /etc/resolv.conf
echo '--- mount/findmnt ---'
findmnt -T /etc/resolv.conf 2>&1 || true
grep -n resolv /proc/mounts || true
echo '--- apparmor? ---'
aa-status 2>&1 | head -5 || true
echo '--- try touch test ---'
touch /etc/resolv.conf.test 2>&1 && rm -f /etc/resolv.conf.test && echo etc_writable || echo etc_not_writable
echo '--- try inplace python rewrite ---'
python3 - <<'PY'
try:
    f=open('/etc/resolv.conf','r+')
    data=f.read()
    print('read ok', repr(data[:60]))
    f.seek(0)
    f.write(data)
    f.close()
    print('inplace rewrite ok')
except Exception as e:
    print('inplace rewrite error', repr(e))
PY
echo '--- backup dir? ---'
ls -la /etc/resolv.conf.bak.* 2>/dev/null || true
cat /etc/resolv.conf
