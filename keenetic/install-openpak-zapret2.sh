#!/bin/sh
# OpenPak zapret2 installer for Keenetic + Entware.
#
# Downloads the latest zapret2 prebuilt release (necronicle/zapret2-z2k fork,
# same nfqws2 engine), installs it to /opt/zapret2, configures iptables mode
# for TCP/443 hostlist desync, installs the OpenPak hostlist, and optionally
# enables a daily cron job that refreshes the hostlist from GitHub.
#
# Requirements on Keenetic:
#   - Entware on a USB drive (/opt);
#   - "Netfilter kernel modules" component enabled in Keenetic UI.
#
# Usage (on the router):
#   /opt/bin/opkg update && /opt/bin/opkg install curl ca-bundle
#   /opt/bin/curl -fsSL https://raw.githubusercontent.com/zkvich/openpak-switch-routing/main/keenetic/install-openpak-zapret2.sh | sh
#
# Options (environment variables):
#   HOSTLIST_UPDATE=1|0   enable/disable daily hostlist update (default: ask; yes when non-interactive)
#   HOSTLIST_URL=<url>    override the hostlist source URL
#
# The script is self-contained; it can also be downloaded and run as a file.
set -eu

ZAPRET_DIR=/opt/zapret2
INIT_SCRIPT=/opt/etc/init.d/S99zapret2
HOOK_SCRIPT=/opt/etc/ndm/netfilter.d/000-zapret2.sh
UPDATER=/opt/sbin/openpak-hostlist-update
HOSTLIST="$ZAPRET_DIR/ipset/zapret-hosts-user.txt"
CRONTAB=/opt/etc/crontab

ZAPRET_REPO="${ZAPRET_REPO:-necronicle/zapret2-z2k}"
REPO_RAW="${REPO_RAW:-https://raw.githubusercontent.com/zkvich/openpak-switch-routing/main}"
REPO_CDN="${REPO_CDN:-https://cdn.jsdelivr.net/gh/zkvich/openpak-switch-routing@main}"
HOSTLIST_UPDATE="${HOSTLIST_UPDATE:-ask}"
HOSTLIST_URL="${HOSTLIST_URL:-}"

log() { printf '%s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

ask_hostlist_update() {
	case "$HOSTLIST_UPDATE" in
		0|1) return 0 ;;
	esac
	HOSTLIST_UPDATE=1
	if [ -r /dev/tty ] && [ -w /dev/tty ]; then
		printf 'Enable daily hostlist update from GitHub (cron)? [Y/n]: ' > /dev/tty
		ans=
		IFS= read -r ans < /dev/tty || ans=
		case "$ans" in
			[Nn]*) HOSTLIST_UPDATE=0 ;;
		esac
	fi
}

valid_hosts() {
	[ -s "$1" ] || return 1
	[ "$(wc -l < "$1")" -ge 5 ] || return 1
	grep -qx 'openpak.org' "$1" || return 1
	if grep -q '<' "$1"; then return 1; fi
	return 0
}

[ "$(id -u)" = 0 ] || die "run this script as root (SSH to the router)"
[ -d /opt ] && [ -x /opt/bin/opkg ] || die "Entware not found in /opt. Install Entware on a USB drive first: https://help.keenetic.com/hc/ru/articles/360021214160"

export PATH="/opt/sbin:/opt/bin:/opt/usr/sbin:/opt/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin"
for cmd in awk sed grep tar gzip; do
	command -v "$cmd" >/dev/null 2>&1 || die "required command not found: $cmd (install Entware busybox: opkg install busybox)"
done

if [ -e "$INIT_SCRIPT" ] && ! grep -q 'OpenPak zapret2' "$INIT_SCRIPT" 2>/dev/null; then
	die "$INIT_SCRIPT already exists and was not installed by this script (z2k or another zapret setup). Remove it first so the two services do not fight over NFQUEUE."
fi
if [ -e /opt/etc/init.d/S99z2k-scheduler ] || [ -e /opt/zapret2/z2k-config-validator.sh ]; then
	die "a z2k installation was found in /opt. Remove z2k first, then run this installer again."
fi

ask_hostlist_update
log "==> OpenPak zapret2 installer for Keenetic"
log "    /opt/zapret2, iptables + NFQUEUE, TCP/443 hostlist only"
if [ "$HOSTLIST_UPDATE" = 1 ]; then
	log "    daily hostlist update: enabled"
else
	log "    daily hostlist update: disabled"
fi

# ---------------------------------------------------------------------------
# Work directory (prefer USB-backed /opt/tmp over RAM /tmp for the archive)
# ---------------------------------------------------------------------------
WORK=/opt/tmp/openpak-zapret2.$$
mkdir -p /opt/tmp 2>/dev/null || true
if [ ! -d /opt/tmp ] || [ ! -w /opt/tmp ]; then
	WORK=/tmp/openpak-zapret2.$$
fi
mkdir -p "$WORK"
trap 'rm -rf "$WORK"' EXIT INT TERM HUP

# ---------------------------------------------------------------------------
# Entware packages
# ---------------------------------------------------------------------------
log "==> Installing Entware packages"
if [ -x /opt/bin/curl ] && ! LD_BIND_NOW=1 /opt/bin/curl --version >/dev/null 2>&1; then
	warn "Entware curl does not start (libcurl mismatch); trying to reinstall libcurl + curl"
	/opt/bin/opkg --force-reinstall install libcurl curl ca-bundle 2>/dev/null || true
fi
if ! /opt/bin/opkg update; then
	warn "opkg update failed; continuing with already installed packages and cached index"
fi

PACKAGES="ca-bundle libcurl curl coreutils-sort grep gzip tar ipset iptables xtables-addons_legacy kmod_ndms openssl-util"
[ "$HOSTLIST_UPDATE" = 1 ] && PACKAGES="$PACKAGES cron"

for pkg in $PACKAGES; do
	if /opt/bin/opkg list-installed 2>/dev/null | grep -q "^$pkg "; then
		continue
	fi
	log "    installing $pkg"
	/opt/bin/opkg install "$pkg" || warn "could not install $pkg (continuing)"
done

if [ ! -x /opt/bin/curl ]; then
	die "/opt/bin/curl is missing; check Entware/opkg (opkg update && opkg install libcurl curl ca-bundle)"
fi
if ! LD_BIND_NOW=1 /opt/bin/curl --version >/dev/null 2>&1; then
	warn "Entware curl does not start (libcurl mismatch); reinstalling libcurl + curl"
	/opt/bin/opkg update || true
	/opt/bin/opkg --force-reinstall install libcurl curl ca-bundle || true
fi
LD_BIND_NOW=1 /opt/bin/curl --version >/dev/null 2>&1 || die "Entware curl still does not start; fix libcurl/curl with: opkg update && opkg --force-reinstall install libcurl curl"

for cmd in iptables ipset; do
	command -v "$cmd" >/dev/null 2>&1 || die "$cmd is missing; install it with: opkg install $cmd"
done
for cmd in tar gzip; do
	command -v "$cmd" >/dev/null 2>&1 || die "$cmd is missing"
done
CURL=/opt/bin/curl

# ---------------------------------------------------------------------------
# Resolve and download the latest zapret2 release
# ---------------------------------------------------------------------------
log "==> Resolving the latest $ZAPRET_REPO release"
REL_TAG=
REL_ASSET_URL=
if "$CURL" -fsSL --connect-timeout 12 -m 30 \
	"https://api.github.com/repos/$ZAPRET_REPO/releases/latest" \
	-o "$WORK/release.json" 2>/dev/null; then
	REL_TAG=$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$WORK/release.json" | head -n 1)
	REL_ASSET_URL=$(sed -n 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*openwrt-embedded\.tar\.gz\)".*/\1/p' "$WORK/release.json" | head -n 1)
fi
if [ -z "$REL_TAG" ]; then
	if "$CURL" -fsSL --connect-timeout 12 -m 30 \
		"https://github.com/$ZAPRET_REPO/releases.atom" \
		-o "$WORK/releases.atom" 2>/dev/null; then
		REL_TAG=$(sed -n 's#.*href="https://github.com/[^"]*/releases/tag/\([^"]*\)".*#\1#p' "$WORK/releases.atom" | head -n 1)
	fi
fi
[ -n "$REL_TAG" ] || die "could not determine the latest release of $ZAPRET_REPO (GitHub unreachable?)"
if [ -z "$REL_ASSET_URL" ]; then
	REL_ASSET_URL="https://github.com/$ZAPRET_REPO/releases/download/$REL_TAG/zapret2-$REL_TAG-openwrt-embedded.tar.gz"
fi
log "    latest release: $REL_TAG"

log "==> Downloading $REL_TAG"
ARCHIVE="$WORK/zapret2.tar.gz"
if ! "$CURL" -fSL --connect-timeout 15 -m 300 --retry 3 --retry-delay 3 \
	-o "$ARCHIVE" "$REL_ASSET_URL"; then
	die "failed to download $REL_ASSET_URL"
fi
[ -s "$ARCHIVE" ] || die "downloaded release archive is empty"

mkdir -p "$WORK/src"
tar -xzf "$ARCHIVE" -C "$WORK/src" || die "failed to extract release archive"
SRC=
for d in "$WORK/src"/*; do
	if [ -d "$d" ]; then SRC="$d"; break; fi
done
[ -n "$SRC" ] && [ -f "$SRC/install_bin.sh" ] || die "unexpected release archive layout (install_bin.sh not found)"

log "==> Selecting nfqws2/mdig/ip2net binaries for this router"
( cd "$SRC" && sh ./install_bin.sh ) || die "no compatible prebuilt binaries found in the release"

# ---------------------------------------------------------------------------
# Download the OpenPak hostlist (repo copy; mirrors as fallback)
# ---------------------------------------------------------------------------
log "==> Downloading OpenPak hostlist"
HOSTS_NEW="$WORK/hosts.new"
HOSTS_OK=0
if [ -n "$HOSTLIST_URL" ]; then
	if "$CURL" -fsSL --connect-timeout 10 -m 30 --retry 2 --retry-delay 2 \
		"$HOSTLIST_URL" -o "$HOSTS_NEW" 2>/dev/null && valid_hosts "$HOSTS_NEW"; then
		HOSTS_OK=1
		log "    hostlist source: $HOSTLIST_URL"
	fi
else
	for url in "$REPO_RAW/openpak-hosts.txt" "$REPO_CDN/openpak-hosts.txt"; do
		if "$CURL" -fsSL --connect-timeout 10 -m 30 --retry 2 --retry-delay 2 \
			"$url" -o "$HOSTS_NEW" 2>/dev/null && valid_hosts "$HOSTS_NEW"; then
			HOSTS_OK=1
			log "    hostlist source: $url"
			break
		fi
	done
fi
if [ "$HOSTS_OK" != 1 ] && [ -z "$HOSTLIST_URL" ]; then
	# Pinned GitHub raw address: helps when DNS/DPI breaks raw.githubusercontent.com
	if "$CURL" -fsSL --connect-timeout 10 -m 30 --resolve raw.githubusercontent.com:443:109.120.146.246 \
		"$REPO_RAW/openpak-hosts.txt" -o "$HOSTS_NEW" 2>/dev/null && valid_hosts "$HOSTS_NEW"; then
		HOSTS_OK=1
		log "    hostlist source: $REPO_RAW/openpak-hosts.txt (pinned address)"
	fi
fi
if [ "$HOSTS_OK" != 1 ]; then
	if [ -f "$HOSTLIST" ]; then
		warn "could not download the hostlist; keeping the existing $HOSTLIST"
		HOSTS_NEW=
	else
		die "could not download the hostlist from ${HOSTLIST_URL:-$REPO_RAW/openpak-hosts.txt} (check network or set HOSTLIST_URL=...)"
	fi
fi

# ---------------------------------------------------------------------------
# Install files
# ---------------------------------------------------------------------------
if [ -x "$INIT_SCRIPT" ]; then
	log "==> Stopping existing OpenPak zapret2 service"
	"$INIT_SCRIPT" stop >/dev/null 2>&1 || true
fi

log "==> Installing zapret2 into $ZAPRET_DIR"
mkdir -p "$ZAPRET_DIR"
cp -R "$SRC"/. "$ZAPRET_DIR"/

# The release ships Lua files compressed; upstream sysv init expects *.lua.
for gz in "$ZAPRET_DIR"/lua/*.lua.gz; do
	[ -f "$gz" ] || continue
	gzip -dc "$gz" > "${gz%.gz}"
done

log "==> Writing $ZAPRET_DIR/config"
cat "$ZAPRET_DIR/config.default" > "$WORK/config"
cat >> "$WORK/config" <<'CONF'

# --- OpenPak direct route overrides (managed by install-openpak-zapret2.sh) ---
# Keenetic has no nftables/fw4 here: use iptables + NFQUEUE.
FWTYPE=iptables
MODE_FILTER=hostlist
NFQWS2_ENABLE=1
NFQWS2_PORTS_TCP=443
NFQWS2_PORTS_UDP=
NFQWS2_TCP_PKT_OUT=20
NFQWS2_TCP_PKT_IN=10
NFQWS2_UDP_PKT_OUT=0
NFQWS2_UDP_PKT_IN=0
FLOWOFFLOAD=donttouch
DISABLE_IPV6=1
# nfqws2 must not run as root; nobody exists on Keenetic firmware.
WS_USER=nobody
# Empty IFACE_WAN = apply mangle rules to all interfaces. Only TCP/443 hosts
# from the hostlist are desynced, UDP is never queued.
IFACE_WAN=
IFACE_WAN6=
NFQWS2_OPT="
--bind-fix4 --bind-fix6 --ipcache-hostname=1 --filter-tcp=443 --filter-l7=tls <HOSTLIST> --payload=tls_client_hello --lua-desync=fake:blob=fake_default_tls:tcp_md5:repeats=1
"
CONF
install -m 0644 "$WORK/config" "$ZAPRET_DIR/config"

if [ -n "$HOSTS_NEW" ]; then
	mkdir -p "$ZAPRET_DIR/ipset"
	install -m 0644 "$HOSTS_NEW" "$HOSTLIST"
fi
[ -s "$HOSTLIST" ] || die "$HOSTLIST is missing or empty"

# ---------------------------------------------------------------------------
# Hostlist updater (repository -> router)
# ---------------------------------------------------------------------------
log "==> Installing hostlist updater $UPDATER"
mkdir -p /opt/sbin
cat > "$UPDATER" <<'UPDATER'
#!/bin/sh
# Refresh the OpenPak zapret2 hostlist from the GitHub repository and restart
# the service when the list changed.  Usage: openpak-hostlist-update [--no-restart]
set -u
export PATH=/opt/sbin:/opt/bin:/opt/usr/sbin:/opt/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin

HOSTLIST=/opt/zapret2/ipset/zapret-hosts-user.txt
INIT=/opt/etc/init.d/S99zapret2
URL_RAW="${OPENPAK_HOSTLIST_URL:-https://raw.githubusercontent.com/zkvich/openpak-switch-routing/main/openpak-hosts.txt}"
URL_CDN="${OPENPAK_HOSTLIST_CDN:-https://cdn.jsdelivr.net/gh/zkvich/openpak-switch-routing@main/openpak-hosts.txt}"

CURL=
for c in /opt/bin/curl /usr/bin/curl /usr/sbin/curl; do
	if [ -x "$c" ]; then CURL="$c"; break; fi
done
if [ -z "$CURL" ]; then
	CURL=$(command -v curl 2>/dev/null || true)
fi
if [ -z "$CURL" ]; then
	echo "openpak-hostlist-update: curl not found" >&2
	exit 1
fi
if [ ! -d "${HOSTLIST%/*}" ]; then
	echo "openpak-hostlist-update: ${HOSTLIST%/*} is missing (is zapret2 installed?)" >&2
	exit 1
fi

tmp="${HOSTLIST}.tmp.$$"
trap 'rm -f "$tmp"' EXIT INT TERM HUP

valid_hostlist() {
	[ -s "$1" ] || return 1
	[ "$(wc -l < "$1")" -ge 5 ] || return 1
	grep -qx 'openpak.org' "$1" || return 1
	if grep -q '<' "$1"; then return 1; fi
	return 0
}

fetch() {
	rm -f "$tmp"
	"$CURL" -fsSL --connect-timeout 10 -m 30 --retry 2 --retry-delay 2 "$1" -o "$tmp" 2>/dev/null || return 1
	valid_hostlist "$tmp"
}

ok=0
for url in "$URL_RAW" "$URL_CDN"; do
	if fetch "$url"; then ok=1; break; fi
done
if [ "$ok" != 1 ] && [ "$URL_RAW" = "https://raw.githubusercontent.com/zkvich/openpak-switch-routing/main/openpak-hosts.txt" ]; then
	rm -f "$tmp"
	if "$CURL" -fsSL --connect-timeout 10 -m 30 --resolve raw.githubusercontent.com:443:109.120.146.246 \
		"$URL_RAW" -o "$tmp" 2>/dev/null && valid_hostlist "$tmp"; then
		ok=1
	fi
fi
if [ "$ok" != 1 ]; then
	echo "openpak-hostlist-update: failed to download a valid hostlist" >&2
	exit 1
fi

if [ -f "$HOSTLIST" ] && cmp -s "$tmp" "$HOSTLIST"; then
	echo "hostlist unchanged: $HOSTLIST"
	exit 0
fi

mv "$tmp" "$HOSTLIST"
chmod 0644 "$HOSTLIST" 2>/dev/null || true
echo "hostlist updated: $HOSTLIST ($(wc -l < "$HOSTLIST") hosts)"

if [ "${1:-}" != "--no-restart" ] && [ -x "$INIT" ]; then
	running=0
	for pf in /var/run/nfqws2_*.pid; do
		[ -f "$pf" ] || continue
		pid=$(cat "$pf" 2>/dev/null || true)
		case "$pid" in ''|*[!0-9]*) continue ;; esac
		if kill -0 "$pid" 2>/dev/null; then running=1; break; fi
	done
	if [ "$running" = 1 ]; then
		echo "restarting zapret2 to apply the new hostlist"
		"$INIT" restart >/dev/null 2>&1 || echo "warning: zapret2 restart failed" >&2
	fi
fi
exit 0
UPDATER
chmod 0755 "$UPDATER"

# ---------------------------------------------------------------------------
# Entware init wrapper (module loading + upstream sysv zapret2)
# ---------------------------------------------------------------------------
log "==> Installing service wrapper $INIT_SCRIPT"
mkdir -p /opt/etc/init.d
cat > "$INIT_SCRIPT" <<'INIT'
#!/bin/sh
# OpenPak zapret2 service wrapper for Keenetic + Entware.
# Thin wrapper around the upstream zapret2 sysv init script.
export PATH=/opt/sbin:/opt/bin:/opt/usr/sbin:/opt/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin

ZAPRET_BASE=/opt/zapret2
ZAPRET_INIT="$ZAPRET_BASE/init.d/sysv/zapret2"
PIDFILE=/var/run/nfqws2_1.pid

fw_insmod() {
	name=$1
	kv=$(uname -r 2>/dev/null)
	for d in "/lib/modules/$kv" "/lib/system-modules/$kv" /lib/modules /lib/system-modules; do
		if [ -f "$d/$name.ko" ]; then
			insmod "$d/$name.ko" 2>/dev/null && return 0
		fi
	done
	f=$(find /lib -name "$name.ko" -type f 2>/dev/null | head -n 1)
	[ -n "$f" ] && insmod "$f" 2>/dev/null && return 0
	return 1
}

module_present() {
	case "$1" in
		xt_multiport) grep -qw multiport /proc/net/ip_tables_matches 2>/dev/null ;;
		xt_connbytes) grep -qw connbytes /proc/net/ip_tables_matches 2>/dev/null ;;
		xt_connmark) grep -qw connmark /proc/net/ip_tables_matches 2>/dev/null ;;
		xt_CONNMARK) grep -qw CONNMARK /proc/net/ip_tables_targets 2>/dev/null ;;
		xt_NFQUEUE) grep -qw NFQUEUE /proc/net/ip_tables_targets 2>/dev/null ;;
		nfnetlink_queue) [ -e /proc/net/netfilter/nfnetlink_queue ] ;;
		*) lsmod 2>/dev/null | grep -q "^$1 " ;;
	esac
}

load_modules() {
	# Keenetic has no working modprobe autoload; load firmware .ko files directly.
	for m in xt_multiport xt_connbytes xt_NFQUEUE nfnetlink_queue xt_CONNMARK xt_connmark; do
		module_present "$m" && continue
		modprobe "$m" 2>/dev/null || true
		module_present "$m" || fw_insmod "$m" || true
		module_present "$m" || echo "WARNING: kernel module $m is not available (enable the Netfilter kernel modules component)" >&2
	done

	if command -v ipset >/dev/null 2>&1; then
		for spec in "bitmap:port|ip_set_bitmap_port|range 0-65535" "hash:ip|ip_set_hash_ip|"; do
			type=${spec%%|*}
			rest=${spec#*|}
			mod=${rest%%|*}
			opts=${rest#*|}
			ipset destroy openpak_probe 2>/dev/null || true
			if ! ipset create openpak_probe "$type" $opts 2>/dev/null; then
				fw_insmod ip_set || true
				fw_insmod "$mod" || true
				ipset destroy openpak_probe 2>/dev/null || true
				ipset create openpak_probe "$type" $opts 2>/dev/null || echo "WARNING: ipset type $type is not available (enable the Netfilter kernel modules component)" >&2
			fi
			ipset destroy openpak_probe 2>/dev/null || true
		done
	fi
}

is_running() {
	[ -f "$PIDFILE" ] || return 1
	pid=$(cat "$PIDFILE" 2>/dev/null || true)
	case "$pid" in ''|*[!0-9]*) return 1 ;; esac
	kill -0 "$pid" 2>/dev/null
}

status() {
	if is_running; then
		echo "zapret2: running (pid $(cat "$PIDFILE"))"
		echo "NFQUEUE rules: $(iptables -w -t mangle -S 2>/dev/null | grep -c 'NFQUEUE' || true)"
		if [ -f /opt/zapret2/ipset/zapret-hosts-user.txt ]; then
			echo "hostlist: /opt/zapret2/ipset/zapret-hosts-user.txt ($(wc -l < /opt/zapret2/ipset/zapret-hosts-user.txt) hosts)"
		fi
		return 0
	fi
	echo "zapret2: stopped"
	return 1
}

[ -x "$ZAPRET_INIT" ] || { echo "ERROR: $ZAPRET_INIT not found" >&2; exit 1; }

case "${1:-}" in
	start)
		load_modules
		"$ZAPRET_INIT" start
		;;
	restart|reload)
		"$ZAPRET_INIT" stop || true
		sleep 1
		load_modules
		"$ZAPRET_INIT" start
		;;
	stop)
		"$ZAPRET_INIT" stop
		;;
	status)
		status
		;;
	start_fw|start-fw|stop_fw|stop-fw|restart_fw|restart-fw|start_daemons|start-daemons|stop_daemons|stop-daemons|restart_daemons|restart-daemons|list_table|list-table)
		"$ZAPRET_INIT" "$1"
		;;
	*)
		echo "Usage: $0 {start|stop|restart|status|start-fw|stop-fw|restart-fw}" >&2
		exit 1
		;;
esac
INIT
chmod 0755 "$INIT_SCRIPT"

# ---------------------------------------------------------------------------
# NDM netfilter.d hook: Keenetic rebuilds iptables on reconnect / policy change
# ---------------------------------------------------------------------------
log "==> Installing NDM netfilter hook $HOOK_SCRIPT"
mkdir -p /opt/etc/ndm/netfilter.d
cat > "$HOOK_SCRIPT" <<'HOOK'
#!/bin/sh
# Keenetic NDM calls this hook when it rebuilds iptables tables (WAN reconnect,
# policy change, etc.). Re-add zapret2 NFQUEUE rules while nfqws2 is running.
# NDM exports: table (filter/nat/mangle/raw), type (iptables/ip6tables).
export PATH=/opt/sbin:/opt/bin:/opt/usr/sbin:/opt/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin

INIT_SCRIPT=/opt/etc/init.d/S99zapret2
PIDFILE=/var/run/nfqws2_1.pid
LOCK_DIR=/tmp/zapret2-restart-fw.lock
PENDING=/tmp/zapret2-restart-fw.pending

[ "${table:-}" = "mangle" ] || [ "${table:-}" = "nat" ] || exit 0
# IPv6 is disabled in the config (DISABLE_IPV6=1); ignore ip6tables events.
[ "${type:-iptables}" = "iptables" ] || exit 0
[ -x "$INIT_SCRIPT" ] || exit 0

# Do not add NFQUEUE rules without a running nfqws2.
is_nfqws2_running() {
	pid=$(cat "$PIDFILE" 2>/dev/null || true)
	case "$pid" in ''|0*|*[!0-9]*) return 1 ;; esac
	kill -0 "$pid" 2>/dev/null || return 1
	exe=$(readlink "/proc/$pid/exe" 2>/dev/null || true)
	case "${exe##*/}" in nfqws2|'nfqws2 (deleted)') return 0 ;; esac
	return 1
}
is_nfqws2_running || exit 0

# Are the NFQUEUE rules already in place? Our config produces three of them
# (mangle POSTROUTING for outgoing, INPUT+FORWARD for incoming). When all are
# present there is nothing to repair; this also prevents a feedback loop when
# NDM reacts to the rules we add ourselves.
nfq_rules_present() {
	dump=$(iptables -w -t mangle -S 2>/dev/null) || return 1
	n=$(printf '%s\n' "$dump" | grep -c -e '-j NFQUEUE')
	case "$n" in ''|*[!0-9]*) return 1 ;; esac
	[ "$n" -ge 3 ]
}

now=$(date +%s 2>/dev/null || echo 0)
if [ -d "$LOCK_DIR" ]; then
	lock_ts=$(date -r "$LOCK_DIR" +%s 2>/dev/null || echo 0)
	[ "$now" -gt 0 ] && [ "$lock_ts" -gt 0 ] && [ $((now - lock_ts)) -gt 60 ] && rmdir "$LOCK_DIR" 2>/dev/null
fi

# Serialize repairs; NDM often fires many hook events in a burst.
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
	: > "$PENDING" 2>/dev/null
	exit 0
fi

(
	sleep 2
	if ! nfq_rules_present; then
		"$INIT_SCRIPT" start_fw >/dev/null 2>&1
	fi

	# If more NDM events arrived during repair, run again (max 3 times).
	n=0
	while [ -f "$PENDING" ] && [ "$n" -lt 3 ]; do
		rm -f "$PENDING" 2>/dev/null
		nfq_rules_present && break
		sleep 2
		"$INIT_SCRIPT" start_fw >/dev/null 2>&1
		n=$((n + 1))
	done
	rmdir "$LOCK_DIR" 2>/dev/null
) >/dev/null 2>&1 </dev/null &
exit 0
HOOK
chmod 0755 "$HOOK_SCRIPT"

# ---------------------------------------------------------------------------
# Optional daily hostlist update via Entware cron
# ---------------------------------------------------------------------------
CRON_OK=0
CRON_MARK='/opt/sbin/openpak-hostlist-update'
if [ "$HOSTLIST_UPDATE" = 1 ]; then
	log "==> Enabling daily hostlist update"
	mkdir -p /opt/etc
	if [ ! -f "$CRONTAB" ]; then
		cat > "$CRONTAB" <<'CRON'
SHELL=/bin/sh
PATH=/opt/sbin:/opt/bin:/usr/sbin:/usr/bin:/sbin:/bin
MAILTO=""
HOME=/
CRON
	fi
	if ! grep -qF "$CRON_MARK" "$CRONTAB"; then
		printf '%s\n' '17 4 * * * root /opt/sbin/openpak-hostlist-update >/dev/null 2>&1' >> "$CRONTAB"
	fi
	if [ -x /opt/etc/init.d/S10cron ]; then
		if /opt/etc/init.d/S10cron restart >/dev/null 2>&1 || /opt/etc/init.d/S10cron start >/dev/null 2>&1; then
			CRON_OK=1
		else
			warn "cron did not start; run '/opt/etc/init.d/S10cron restart' manually"
		fi
	else
		warn "Entware cron init script (/opt/etc/init.d/S10cron) not found; cron package is probably missing"
	fi
else
	log "==> Daily hostlist update disabled"
	if [ -f "$CRONTAB" ] && grep -qF "$CRON_MARK" "$CRONTAB"; then
		grep -vF "$CRON_MARK" "$CRONTAB" > "$CRONTAB.tmp" && mv "$CRONTAB.tmp" "$CRONTAB"
		if [ -x /opt/etc/init.d/S10cron ]; then
			/opt/etc/init.d/S10cron restart >/dev/null 2>&1 || true
		fi
	fi
fi

# ---------------------------------------------------------------------------
# Start and verify
# ---------------------------------------------------------------------------
log "==> Starting zapret2"
if ! "$INIT_SCRIPT" start; then
	die "zapret2 failed to start; check that the 'Netfilter kernel modules' component is enabled and run '$INIT_SCRIPT start' for details"
fi
sleep 2
if ! "$INIT_SCRIPT" status; then
	die "nfqws2 is not running after start; check kernel modules (Netfilter) and try '$INIT_SCRIPT restart'"
fi

cat <<EOF

Done: zapret2 $REL_TAG installed.

  engine:      $ZAPRET_DIR (nfqws2, iptables + NFQUEUE)
  hostlist:    $HOSTLIST ($(wc -l < "$HOSTLIST") hosts)
  daily cron:  $([ "$HOSTLIST_UPDATE" = 1 ] && { [ "$CRON_OK" = 1 ] && echo "enabled (17 4 * * *)" || echo "scheduled, but cron is not running"; } || echo "disabled")

Commands:
  $INIT_SCRIPT status
  $INIT_SCRIPT restart
  $INIT_SCRIPT stop
  $UPDATER              # refresh hostlist now and restart if changed
  iptables -w -t mangle -S | grep NFQUEUE

Only TCP/443 from the hostlist is desynchronized; UDP (STUN, P2P, nncs) is
never queued by zapret2, so NAT stays B/C instead of D.
EOF
