#!/bin/sh
# Refresh the zapret2 hostlist from the live OpenPak network profile.
#
# Usage: update-openpak-hostlist.sh [--no-restart]
#
# The profile redirects many Nintendo hostnames to the OpenPak server.
# Switch Patcher applies those redirects in /atmosphere/hosts on the console;
# zapret2 only needs the same names in its TLS hostlist to bypass DPI on
# TCP/443. UDP (P2P, STUN, nncs 10025/10125) is not touched by zapret2.
set -eu

HOSTLIST="${HOSTLIST:-/opt/zapret2/ipset/zapret-hosts-user.txt}"
PROFILE_URL="${PROFILE_URL:-https://openpak.org/api/v1/network/profile?platform=switch}"

PROFILE_TMP="$(mktemp /tmp/openpak-profile.XXXXXX)"
OUT_TMP="$(mktemp /tmp/openpak-hostlist.XXXXXX)"
trap 'rm -f "$PROFILE_TMP" "$OUT_TMP"' EXIT

curl -4 -fsS --connect-timeout 10 -m 30 \
  --retry 5 --retry-delay 2 --retry-all-errors \
  "$PROFILE_URL" -o "$PROFILE_TMP"

python3 - "$PROFILE_TMP" "$OUT_TMP" <<'PY'
import json
import sys

profile_path, out_path = sys.argv[1], sys.argv[2]
with open(profile_path, encoding="utf-8") as f:
    profile = json.load(f)

redirect = profile.get("redirect") or {}
hosts = ["openpak.org"]

# Suffix families in the profile are written as ".example.com".
for suffix in redirect.get("suffixes") or []:
    hosts.append(str(suffix).lstrip("."))
for exact in redirect.get("exact") or []:
    hosts.append(str(exact))
for override in (redirect.get("overrides") or {}).keys():
    hosts.append(str(override))

# Explicit names used for diagnostics and observed Switch endpoints.
hosts += [
    "savanna.srv.nintendo.net",
    "web-lp1.share.srv.nintendo.net",
    "nncs2-lp1.n.n.srv.nintendo.net",
]

seen = set()
lines = []
for host in hosts:
    host = host.strip().lower().rstrip(".")
    if host and host not in seen:
        seen.add(host)
        lines.append(host)

if not lines:
    raise SystemExit("empty hostlist, refusing to overwrite")

with open(out_path, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(lines) + "\n")

print("generated %d hosts" % len(lines))
PY

if [ -f "$HOSTLIST" ] && cmp -s "$OUT_TMP" "$HOSTLIST"; then
    echo "hostlist unchanged: $HOSTLIST"
    exit 0
fi

mkdir -p "$(dirname "$HOSTLIST")"
cp "$OUT_TMP" "$HOSTLIST"
echo "hostlist updated: $HOSTLIST"

if [ "${1:-}" != "--no-restart" ] && systemctl is-active --quiet zapret2 2>/dev/null; then
    systemctl restart zapret2
    echo "zapret2 restarted"
fi
