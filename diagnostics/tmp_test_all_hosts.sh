#!/bin/bash
set -u
OUT=/tmp/host_redirect_test.tsv
: > "$OUT"
total=0; fail=0
while IFS= read -r h; do
  h=$(echo "$h" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  case "$h" in ''|'#'*) continue;; esac
  total=$((total+1))
  res=$(curl -k -4 -sS -m 6 --connect-timeout 3 --resolve "$h:443:145.241.199.19" -o /dev/null -w '%{http_code}\t%{time_total}\t%{size_download}' "https://$h/" 2>/tmp/host_curl_err)
  rc=$?
  if [ $rc -ne 0 ]; then
    fail=$((fail+1))
    printf '%s\tRC=%s\t%s\n' "$h" "$rc" "$(tr '\n' ' ' </tmp/host_curl_err | cut -c1-160)" >> "$OUT"
  else
    code=$(printf '%s' "$res" | cut -f1); t=$(printf '%s' "$res" | cut -f2); sz=$(printf '%s' "$res" | cut -f3)
    # Report only slow or 5xx/000 responses as suspicious.
    if [ "$code" = 000 ] || [ "${code#5}" != "$code" ] || awk -v t="$t" 'BEGIN{exit !(t>3.0)}'; then
      printf '%s\tcode=%s\ttime=%s\tsize=%s\n' "$h" "$code" "$t" "$sz" >> "$OUT"
    fi
  fi
done < /opt/zapret2/ipset/zapret-hosts-user.txt
echo "tested=$total curl_rc_failures=$fail suspicious_or_failures=$(wc -l < "$OUT")"
cat "$OUT"
