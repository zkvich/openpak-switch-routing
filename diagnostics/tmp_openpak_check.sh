#!/bin/sh
echo "--- DNS openpak.org ---"
getent ahostsv4 openpak.org | head -5
echo "--- curl openpak.org ---"
curl -sS -m 12 -o /dev/null -w 'HTTP %{http_code} time=%{time_total}s size=%{size_download}\n' https://openpak.org/ || echo FAIL
echo "--- profile API ---"
curl -sS -m 12 'https://openpak.org/api/v1/network/profile?platform=switch' | head -c 3000; echo
echo "--- ceiling API ---"
for i in 1 2 3; do
  curl -sS -m 12 -o /dev/null -w 'HTTP %{http_code} time=%{time_total}s size=%{size_download}\n' 'https://openpak.org/api/v1/network/ceiling' || echo FAIL
done
echo "--- tcp 443 SNI test openssl ---"
echo | timeout 8 openssl s_client -connect openpak.org:443 -servername openpak.org 2>&1 | head -12
