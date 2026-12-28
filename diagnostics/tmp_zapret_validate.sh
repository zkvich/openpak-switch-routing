#!/bin/bash
echo "--- resolv.conf ---"
cat /etc/resolv.conf
echo "--- DNS tests ---"
for i in 1 2 3 4 5; do
  printf 'getent ahostsv4 attempt %s: ' "$i"
  timeout 8 getent ahostsv4 openpak.org | awk '{print $1}' | sort -u | tr '\n' ' '
  echo "rc=$?"
done
echo "--- curl -4 repeated with zapret2 ---"
for round in 1 2 3 4 5; do
  echo "== round $round $(date +%T) =="
  for u in 'https://openpak.org/' 'https://openpak.org/api/v1/network/profile?platform=switch' 'https://openpak.org/api/v1/network/ceiling' 'https://openpak.org/api/v1/network/ca.pem'; do
    printf '%-62s ' "$u"
    curl -4 -sS -m 10 -o /dev/null -w 'code=%{http_code} time=%{time_total} size=%{size_download}\n' "$u" || echo "curl_rc=$?"
  done
done
