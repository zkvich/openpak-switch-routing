#!/bin/sh
echo "--- direct GET profile API (no bypass) ---"
rm -f /tmp/op_profile.json
curl -sS -m 20 -o /tmp/op_profile.json -w 'HTTP %{http_code} time=%{time_total}s size=%{size_download} speed=%{speed_download}\n' 'https://openpak.org/api/v1/network/profile?platform=switch' || echo "curl failed rc=$?"
ls -l /tmp/op_profile.json 2>/dev/null
echo "--- direct GET ca.pem ---"
curl -sS -m 10 -o /dev/null -w 'HTTP %{http_code} time=%{time_total}s size=%{size_download}\n' 'https://openpak.org/api/v1/network/ca.pem' || echo "curl failed rc=$?"
echo "--- direct GET root with range / full ---"
curl -sS -m 20 -o /dev/null -w 'HTTP %{http_code} time=%{time_total}s size=%{size_download}\n' 'https://openpak.org/' || echo "curl failed rc=$?"
