#!/usr/bin/env python3
"""Rebuild openpak-hosts.txt from the live OpenPak network profile.

The list is what zapret2 desynchronizes on TCP/443 (TLS ClientHello with SNI).
It is built the same way OpenPak Switch Patcher builds its Atmosphere hosts
block (openpak/switch-patcher, AGPL-3.0-only):

  * ceiling.c: openpak_family_valid(), hostname_valid(), ipv4_valid(),
    openpak_ceiling_covers(), openpak_profile_policy()
  * hosts.c:   effective_rules() -- "*.family" plus the apex, exact names,
    overrides last.

So only names inside the signed ceiling families are emitted, exactly the
names the console will send to the OpenPak server. "never" names are never
redirected by the patcher and are not emitted here either. The ceiling's
Ed25519 signature is not checked: the ceiling only bounds which profile names
may be redirected, and a forged answer could at worst make this list narrower
or wider, not change the console. For the same reason the profile's own TLS
from openpak.org is what matters, and this script just reads the same public
endpoints the patcher reads:

  https://openpak.org/api/v1/network/ceiling
  https://openpak.org/api/v1/network/profile?platform=switch

Usage:
  python3 tools/update-openpak-hosts.py            # rewrite openpak-hosts.txt
  python3 tools/update-openpak-hosts.py --check    # exit 1 if it would change
"""

import argparse
import base64
import json
import os
import sys
import tempfile
import urllib.error
import urllib.request

CEILING_URL = "https://openpak.org/api/v1/network/ceiling"
PROFILE_URL = "https://openpak.org/api/v1/network/profile?platform=switch"
USER_AGENT = "openpak-hosts-updater"

# Keep in sync with switch-patcher source/policy.h and source/ceiling.h.
HOST_MAX = 160
FAMILY_MAX = 128

# Not in the profile's redirect rules, but useful to desynchronize on the
# gateway: the patcher itself fetches the profile and ceiling from openpak.org,
# and the console has been observed talking to savanna.srv.nintendo.net.
EXTRA_HEAD = ["openpak.org"]
EXTRA_TAIL = ["savanna.srv.nintendo.net"]


def fetch_json(url, timeout=30):
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def family_valid(f):
    """Mirror of openpak_family_valid(): ".example.com"."""
    n = len(f)
    if n < 4 or n >= FAMILY_MAX or not f.startswith("."):
        return False
    labels = 0
    p = f[1:]
    while p:
        label, dot, rest = p.partition(".")
        if not label or len(label) > 63 or label.startswith("-") or label.endswith("-"):
            return False
        if any(not (("a" <= c <= "z") or ("0" <= c <= "9") or c == "-") for c in label):
            return False
        labels += 1
        if dot and not rest:
            return False  # trailing dot
        p = rest if dot else ""
    return labels >= 2


def hostname_valid(h):
    """Mirror of hostname_valid(): lowercase letters, digits, '-', '.'."""
    n = len(h)
    if n == 0 or n >= HOST_MAX - 2 or h.startswith(".") or h.endswith("."):
        return False
    for i, c in enumerate(h):
        if not (("a" <= c <= "z") or ("0" <= c <= "9") or c in "-."):
            return False
        if c == "." and i + 1 < n and h[i + 1] == ".":
            return False
    return True


def ipv4_valid(s):
    """Mirror of ipv4_valid()."""
    parts = s.split(".")
    if len(parts) != 4:
        return False
    for part in parts:
        if not (1 <= len(part) <= 3 and part.isdigit()):
            return False
        if int(part) > 255:
            return False
    return True


def ceiling_covers(families, name):
    """Mirror of openpak_ceiling_covers(): the apex or anything below it."""
    for f in families:
        if name == f[1:] or name.endswith(f):
            return True
    return False


def build_hosts(ceiling, profile):
    """Return (hosts, dropped, note) for the live profile and ceiling envelope."""
    payload_b64 = ceiling["payload"]
    payload = json.loads(
        base64.urlsafe_b64decode(payload_b64 + "=" * (-len(payload_b64) % 4))
    )
    families = [
        f for f in (payload.get("platforms") or {}).get("switch") or []
        if isinstance(f, str) and family_valid(f)
    ]
    if not families:
        raise SystemExit("ceiling has no valid switch families, refusing to continue")

    redirect = profile.get("redirect") or {}
    hosts = []
    dropped = []

    in_redirect = []  # order: suffixes, exact, overrides -- matches hosts.c output
    for suffix in redirect.get("suffixes") or []:
        if not isinstance(suffix, str) or not family_valid(suffix) or not ceiling_covers(families, suffix):
            dropped.append(str(suffix))
            continue
        # hosts.c writes "*.family" and the apex; a bare family covers both in zapret2.
        in_redirect.append(suffix[1:])

    for exact in redirect.get("exact") or []:
        if not isinstance(exact, str) or not hostname_valid(exact) or not ceiling_covers(families, exact):
            dropped.append(str(exact))
            continue
        in_redirect.append(exact)

    for name, addr in (redirect.get("overrides") or {}).items():
        if (not isinstance(name, str) or not isinstance(addr, str)
                or not hostname_valid(name) or not ipv4_valid(addr)
                or not ceiling_covers(families, name)):
            dropped.append(str(name))
            continue
        in_redirect.append(name)

    # "never" names cannot be expressed in a hosts file under a wildcard, and
    # the profile lists them outside redirect suffixes/exact anyway.
    never = [str(n) for n in redirect.get("never") or []]

    seen = set()
    for host in EXTRA_HEAD + in_redirect + EXTRA_TAIL:
        host = host.strip().lower().rstrip(".")
        if host and host not in seen:
            if not hostname_valid(host):
                raise SystemExit("invalid host generated: %r" % host)
            seen.add(host)
            hosts.append(host)

    if not hosts:
        raise SystemExit("empty hostlist, refusing to write")
    if "openpak.org" not in seen:
        raise SystemExit("openpak.org missing from generated hostlist")

    note = "ceiling %s, %d switch families; profile generated_at=%s" % (
        payload.get("version"), len(families), profile.get("generated_at"))
    if dropped:
        note += "; outside ceiling or invalid (skipped): %s" % ", ".join(dropped)
    if never:
        note += "; never (not redirected): %s" % ", ".join(never)
    return hosts, note


def render(hosts):
    return "\n".join(hosts) + "\n"


def main(argv=None):
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ap = argparse.ArgumentParser(description="Rebuild openpak-hosts.txt from the live OpenPak profile.")
    ap.add_argument("--out", default=os.path.join(root, "openpak-hosts.txt"),
                    help="output file (default: openpak-hosts.txt in the repo root)")
    ap.add_argument("--ceiling-url", default=CEILING_URL)
    ap.add_argument("--profile-url", default=PROFILE_URL)
    ap.add_argument("--check", action="store_true",
                    help="do not write; exit 1 if the file differs from the current one")
    args = ap.parse_args(argv)

    try:
        ceiling = fetch_json(args.ceiling_url)
        profile = fetch_json(args.profile_url)
    except (urllib.error.URLError, OSError, ValueError) as exc:
        raise SystemExit("cannot fetch OpenPak data: %s" % exc)

    hosts, note = build_hosts(ceiling, profile)
    text = render(hosts).encode("utf-8")

    current = None
    if os.path.exists(args.out):
        with open(args.out, "rb") as f:
            current = f.read()

    print("%s: %d hosts (%s)" % (os.path.basename(args.out), len(hosts), note))

    if args.check:
        if current == text:
            print("up to date")
            return 0
        print("out of date: run tools/update-openpak-hosts.py")
        return 1

    if current == text:
        print("unchanged")
        return 0

    directory = os.path.dirname(os.path.abspath(args.out))
    fd, tmp = tempfile.mkstemp(prefix=".openpak-hosts.", dir=directory)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(text)
        os.replace(tmp, args.out)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)
    print("written: %s" % args.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
