#!/bin/bash
echo "--- nft table (head) ---"
nft list table inet zapret2 2>&1 | head -120
echo "--- processes ---"
pgrep -af '/opt/zapret2/nfq2/nfqws2' || true
echo "--- URL tests ---"
urls=(
  'https://openpak.org/'
  'https://openpak.org/api/v1/network/profile?platform=switch'
  'https://openpak.org/api/v1/network/ceiling'
  'https://openpak.org/api/v1/network/ca.pem'
)
for u in "${urls[@]}"; do
  printf '%-65s ' "$u"
  curl -sS -m 12 -o /dev/null -w 'code=%{http_code} time=%{time_total} size=%{size_download} speed=%{speed_download}\n' "$u" || echo "curl_rc=$?"
done
echo "--- direct IP 145.241.199.19:443 ---"
timeout 5 bash -c '</dev/tcp/145.241.199.19/443' && echo "tcp443 open" || echo "tcp443 fail"
