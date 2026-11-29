. /fw/tests/lib.sh
lw_setup
if [ "${QUALITY_REAL:-0}" = 0 ]; then
cat >>/usr/lib/lw/bands.sh <<'BANDS'
lw_bands_set() { echo lw_bands_set >>"$LW_TEST/events"; return 1; }
lw_bands_write() { echo lw_bands_write >>"$LW_TEST/events"; return 1; }
BANDS
fi
export PATH="/fw/tests/quality/stubs:$PATH"
export LW_QUALITY_STATS="$T/counters"
Q=/var/run/lw-quality
mkdir -p /var/run
: >/var/run/lw-modem-mode.done
mkdir -p "$T/counters/wwan0/statistics"
echo 0 >"$T/counters/wwan0/statistics/rx_bytes"
echo 0 >"$T/counters/wwan0/statistics/tx_bytes"
echo 100 >"$T/birth"
echo '41 60001 3' >"$T/cell"
: >"$T/pings"
: >"$T/at-calls"
: >"$T/ping-calls"
lw_session v4
touch /etc/config/lonewrt
uci set lonewrt.modem=modem
uci set lonewrt.modem.bands=3,20
uci set lonewrt.modem.quality_skip=03
uci set lonewrt.modem.quality=observe
assert_read_only() {
    if grep -qvE '^AT\+(ZCELLINFO|CEREG|ZNLOCKBAND)\?$' "$T/at-calls" || [ -s "$T/events" ]; then
        lw_fail "forbidden service action"
    fi
}
[ "${QUALITY_REAL:-0}" = 1 ] || trap assert_read_only EXIT

. /fw/tests/quality/procd.inc

run() {
    : >"$T/echo-starts"
    start_service
    LW_QUALITY_PASSES=$1 run_configured
}
logs() { grep -cF "$1" "$T/syslog" || :; }
moves() { lw_expect_eq "$(logs 'would leave cell')" "$1" "simulated exclusions"; }
ping_at() { printf '%s %s %s %s\n' "$1" "${3:-*}" "$2" "${4:-3}" >>"$T/pings"; }
burst() {
    ping_at "$1" 220
    ping_at "$(($1 + 10))" "$2"
    ping_at "$(($1 + 20))" "$3"
    ping_at "$(($1 + 30))" "$4"
}
slow() { printf '* * 220 3\n' >"$T/pings"; }
count_pings() { lw_expect_eq "$(wc -l <"$T/ping-calls")" "$1" "ping count"; }
