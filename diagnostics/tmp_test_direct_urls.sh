#!/bin/bash
urls=(
  'https://openpak.org/'
  'https://openpak.org/api/v1/network/profile?platform=switch'
  'https://openpak.org/api/v1/network/ceiling'
  'https://openpak.org/api/v1/network/ca.pem'
)
for round in 1 2 3; do
  echo "===== round $round $(date +%T) ====="
  for u in "${urls[@]}"; do
    printf '%-65s ' "$u"
    curl -sS -m 12 -o /dev/null -w 'code=%{http_code} time=%{time_total} size=%{size_download} speed=%{speed_download}\n' "$u" || echo "curl_rc=$?"
  done
done
echo '--- routes/rules ---'
ip rule show
ip route show table main
ip route show table all | grep -E 'awg|51820|default' || true
