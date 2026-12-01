#!/bin/sh
# Times the read interface on a made-up year (SPEC R83 read speed, R37: a view well under 30 s). RAM
# only: the data go to /tmp/lw-presence-bench, nothing touches /etc, flash or the router's lw_state (the
# alert switches are off for the bench through an own uci directory, so the load never goes sample by
# sample and no events file is written). Run it in the test sandbox (tests/run-all.sh presence does,
# with a short year) or on the router:
#   copy tests/presence/bench.sh and genyear.awk to /tmp, the program of the image to /tmp/lwp/lw-presence
#   and its awk files (usr/share/lw/presence/*.awk) to /tmp/lwp/awk, then
#   LW_PRESENCE_BIN=/tmp/lwp/lw-presence LW_PRESENCE_LIB=/tmp/lwp/awk BENCH_DAYS=365 sh /tmp/bench.sh
# BENCH_DAYS is the length of the made-up year (default 365). Prints `<name> <seconds>` lines and the
# size of the history (here in RAM, on a router it would be on flash). Needs /usr/lib/lw/common.sh of
# the image next to a busybox with awk. The targets on the router (session decision): `/presence` set
# of `multi` 5 s, any single view 3 s, the LuCI page set 8 s, csv hours 15 s, the recompute 120 s; the
# pass that does the 6-hour write must end within its 60 s; on x86 (about 10 times faster) the
# `/presence` set should take 0,5 s.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
BIN=${LW_PRESENCE_BIN:-lw-presence}
DAYS=${BENCH_DAYS:-365}
if [ -n "${LW_TEST:-}" ]; then
    # inside the test sandbox (tests/run-all.sh): the image's files over the rootfs, a short year
    cp -a /fw/src/files/. /
    [ -n "${BENCH_DAYS:-}" ] || DAYS=45
    BENCH_DIR=${BENCH_DIR:-/tmp/lw-presence.bench}
fi
D0=5908020
B=${BENCH_DIR:-/tmp/lw-presence-bench}

LW_PRESENCE_FLASH=$B/flash
LW_PRESENCE_RUN=$B/run
LW_PRESENCE_TZ='CET-1CEST,M3.5.0,M10.5.0/3'
LW_PRESENCE_NOW_FILE=$B/now
LW_PRESENCE_OFFMARK=$B/deleting
LW_PRESENCE_CRON=$B/cron
LW_PRESENCE_SYS=$B/sys
LW_PRESENCE_NAMES=$B/names
LW_PRESENCE_LEASES=$B/leases
LW_PRESENCE_NTP=$B/ntp
LW_PRESENCE_STATE_DIR=$B/uci
export LW_PRESENCE_FLASH LW_PRESENCE_RUN LW_PRESENCE_TZ LW_PRESENCE_NOW_FILE LW_PRESENCE_OFFMARK \
    LW_PRESENCE_CRON LW_PRESENCE_SYS LW_PRESENCE_NAMES LW_PRESENCE_LEASES LW_PRESENCE_NTP LW_PRESENCE_STATE_DIR
NOW=$(((D0 + DAYS * 288) * 300 + 60))

# seconds with two decimals from /proc/uptime (busybox date counts whole seconds only)
now_s() { cut -d' ' -f1 /proc/uptime; }
# lap NAME COMMAND...: runs it, prints the seconds it took
lap() {
    _n=$1
    shift
    _t0=$(now_s)
    "$@" >"$B/out.$_n" 2>&1 || echo "bench: $_n failed: $(tail -n 3 "$B/out.$_n")" >&2
    _t1=$(now_s)
    awk -v a="$_t0" -v b="$_t1" -v n="$_n" 'BEGIN { printf "%-14s %6.2f s\n", n, b - a }'
}

mkdir -p "$B"
trash_b() {
    for _f in "$B"/*; do
        [ -e "$_f" ] || continue
        rm -r "$_f"
    done
}
trash_b
mkdir -p "$B/flash" "$B/run" "$B/sys" "$B/uci"
: >"$B/ntp"
echo "$NOW" >"$B/now"
# the bench's own switches: presence on, no alert, whatever the router's lw_state says
printf "config settings 'settings'\n\toption presence '1'\n\toption alert_arrived '0'\n\toption alert_empty '0'\n" >"$B/uci/lw_state"

if [ -n "${LW_TEST:-}" ]; then
    # The UCI CLI splits an absolute package lookup on dots, including dots in a directory name.
    "$BIN" cron-sync
    grep -q 'lw-presence sample' "$B/cron"
fi

echo "made-up year: $DAYS days, 30 devices, the clock at its end"
lap generate sh -c "awk -v d0=$D0 -v days=$DAYS -v seed=1 -f '$HERE/genyear.awk' >'$B/year.feed'"
lap load sh -c "'$BIN' _feed <'$B/year.feed'"
lap flush "$BIN" flush
rm -f "$B/year.feed"
echo "history: $(du -sk "$B/flash" | cut -f1) kB in $(find "$B/flash" -type f | wc -l | tr -d ' ') files (cap 1024 kB)"

# the recompute alone (the class table and the checkpoint), then every view with the cache warm
lap recompute "$BIN" _cache
lap classes "$BIN" query classes
lap calendar "$BIN" query calendar
lap stays "$BIN" query stays
lap hours "$BIN" query hours
lap day "$BIN" query day "$(date -d "@$((NOW - 40 * 86400))" +%Y-%m-%d)"
lap now "$BIN" query now
lap gaps "$BIN" query gaps
lap nights "$BIN" query nights
lap csv-stays "$BIN" query csv stays "$B/stays.csv"
lap csv-hours "$BIN" query csv hours "$B/hours.csv"
echo "csv sizes: stays $(wc -c <"$B/stays.csv") B, hours $(wc -c <"$B/hours.csv") B (cap 524288 B)"

# the sets of one call each: the bot's /presence (the month, its stays, the no-data hours, the nights), its
# Year button (R86i: 12 months of the calendar, the stays of 366 days, the gaps) and the LuCI page (now, 12 months of the calendar, nights, the stays of 30 days, the hours, gaps, devices)
M1=$(date -d "@$((NOW - 3 * 86400))" +%Y-%m)
M12=$(date -d "@$((NOW - 330 * 86400))" +%Y-%m)
G1=$(date -d "@$((NOW - 30 * 86400))" +%Y-%m-%d)
G2=$(date -d "@$((NOW - 3 * 86400))" +%Y-%m-%d)
lap multi-presence "$BIN" query multi "calendar:$M1" "stays:$M1" "gaps:$G1:$G2" nights
lap multi-year "$BIN" query multi "calendar:$M12:12" stays:366 gaps
lap multi-luci "$BIN" query multi now "calendar:$M12:12" nights stays:30 hours:30 gaps classes:30

# a cold read: no cache, so the read makes it first
rm -rf "$B/run/cache"
lap cold-read "$BIN" query calendar
# a 5-min pass that does the 6-hour write (the recompute goes to a detached child, the pass ends
# without it); it takes the router's real sources, the data stay in the bench directory
echo 1 >"$B/run/flushed.at"
LW_PRESENCE_CACHE_FG=
export LW_PRESENCE_CACHE_FG
lap pass-write "$BIN" sample
unset LW_PRESENCE_CACHE_FG
sleep 1
lap pass-recompute flock "$B/run/cbuild.lock" true   # the detached child that follows it
echo "pass line: $(tail -n 1 "$B/run/raw" 2>/dev/null | cut -c1-20)"
trash_b
