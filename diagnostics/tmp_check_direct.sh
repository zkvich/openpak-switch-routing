#!/bin/sh
systemctl reset-failed awg-quick@awg0 2>/dev/null || true

echo "--- external IP (direct WAN?) ---"
curl -s --max-time 10 https://api.ipify.org; echo
curl -s --max-time 10 -4 https://ifconfig.me; echo

echo "--- direct TCP checks ---"
for ip in 145.241.199.19 145.241.228.207; do
  for p in 443 22181 10025 33334 33335; do
    if timeout 4 bash -c "</dev/tcp/$ip/$p" >/dev/null 2>&1; then
      echo "$ip:$p OK"
    else
      echo "$ip:$p FAIL"
    fi
  done
done

echo "--- DNS ---"
getent hosts github.com | head -3
