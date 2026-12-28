#!/bin/bash
set -u
echo "=== HTTP (port 80) openpak.org / server, direct ==="
for u in 'http://openpak.org/' 'http://openpak.org/api/v1/network/profile?platform=switch' 'http://145.241.199.19/' 'http://145.241.199.19/api/v1/network/profile?platform=switch'; do
  printf '%-65s ' "$u"
  curl -4 -sS -m 10 -H 'Host: openpak.org' -o /tmp/http-test.out -w 'code=%{http_code} conn=%{time_connect} ttfb=%{time_starttransfer} total=%{time_total} size=%{size_download} ip=%{remote_ip}\n' "$u" || echo "curl_rc=$? size=$(stat -c %s /tmp/http-test.out 2>/dev/null || echo 0)"
  head -c 100 /tmp/http-test.out 2>/dev/null | tr '\n' ' '; echo
done
echo "=== HTTPS server ports 443/22181 with SNI openpak.org and redirect hosts ==="
for spec in \
 '145.241.199.19:443|openpak.org|/' \
 '145.241.199.19:443|hac.lp1.savanna.srv.nintendo.net|/top' \
 '145.241.199.19:22181|openpak.org|/' \
 '145.241.199.19:22181|hac.lp1.savanna.srv.nintendo.net|/top' \
 '145.241.199.19:80|openpak.org|/' ; do
  addr=${spec%%|*}; rest=${spec#*|}; sni=${rest%%|*}; path=${rest#*|}
  printf '%-22s %-42s %-6s ' "$addr" "$sni" "$path"
  curl -k -4 -sS -m 10 --connect-timeout 5 --resolve "$sni:${addr##*:}:${addr%:*}" -o /tmp/srv-test.out -w 'code=%{http_code} conn=%{time_connect} ttfb=%{time_starttransfer} total=%{time_total} size=%{size_download}\n' "https://$sni:${addr##*:}$path" || echo "curl_rc=$? size=$(stat -c %s /tmp/srv-test.out 2>/dev/null || echo 0)"
done
echo "=== HTTP server on 22181 plain? ==="
curl -sS -m 8 -o /dev/null -w 'http://145.241.199.19:22181/ code=%{http_code} total=%{time_total} size=%{size_download}\n' http://145.241.199.19:22181/ || true
echo "=== 22181 raw TCP connect ==="
for ip in 145.241.199.19 145.241.228.207; do for p in 80 443 22181; do if timeout 3 bash -c "</dev/tcp/$ip/$p" 2>/dev/null; then echo "$ip:$p open"; else echo "$ip:$p fail"; fi; done; done
