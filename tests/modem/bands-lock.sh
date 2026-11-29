# R96: boot takes the bands lock before the AT lock and releases it around waits.
. /fw/tests/lib.sh
. /fw/tests/modem/helpers.inc
modem_setup 1,3,8,20,28,32
export LW_BANDS_LOCK=/tmp/test-bands.lock
export LW_MODEM_SETTLE=41 LW_MODEM_RETRY=42 LW_MODEM_BANDS_WAIT=30

LW_TEST_FLOCK=$(command -v flock)
export LW_TEST_FLOCK
mkdir "$T/bin"
cat >"$T/bin/flock" <<'FLOCK'
#!/bin/sh
if [ "$*" = '-x 7' ]; then
    "$LW_TEST_FLOCK" -n 7 && exit 0
    touch "$LW_TEST/bands-contended"
fi
case ${6:-} in
    AT+ZNLOCKBAND*)
        if "$LW_TEST_FLOCK" -n "$LW_BANDS_LOCK" true; then
            printf '%s\n' "$6" >>"$LW_TEST/bad-lock-order"
        fi ;;
esac
exec "$LW_TEST_FLOCK" "$@"
FLOCK
cat >"$T/bin/sleep" <<'SLEEP'
#!/bin/sh
case $1 in
    41) pause=settle ;;
    42) pause=retry ;;
    *) exec /bin/sleep "$@" ;;
esac
touch "$LW_TEST/$pause-ready"
exec timeout 30 sh -c 'until [ -f "$1" ]; do /bin/sleep 1; done' \
    sh "$LW_TEST/$pause-release"
SLEEP
chmod +x "$T/bin/flock" "$T/bin/sleep"
export PATH="$T/bin:$PATH"

wait_flag() {
    timeout 20 sh -c 'until [ -f "$1" ]; do /bin/sleep 1; done' sh "$T/$1" ||
        lw_fail "no $1 signal"
}

hold_bands() {
    (
        exec 7>"$LW_BANDS_LOCK"
        flock -x 7 || exit 1
        touch "$T/holder-ready"
        until [ -f "$T/release-holder" ]; do sleep 1; done
    ) &
    holder=$!
    wait_flag holder-ready
}

release_bands() {
    touch "$T/release-holder"
    wait "$holder"
    rm "$T/holder-ready" "$T/release-holder"
}

sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_flag settle-ready
flock -n "$LW_BANDS_LOCK" true || lw_fail "bands lock held during settle"
hold_bands
touch "$T/settle-release"
wait_flag bands-contended
lw_expect_eq "$(count "$T/at-calls" 'AT+ZNLOCKBAND')" 0 "band commands during lock wait"
release_bands
wait_log "modem OK:.*(attempt 1)" 8
lw_expect_eq "$(cat "$T/modem/bands")" 88080085 "mask after lock released"
wait_gone 'lw-modem-mode' 5

echo 880800C5 >"$T/modem/bands"
: >"$T/at-calls"
: >"$T/syslog"
export LW_MODEM_SETTLE=0 LW_MODEM_BANDS_WAIT=1
hold_bands
sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_flag retry-ready
lw_expect_grep "$T/syslog" "bands lock busy"
lw_expect_eq "$(count "$T/at-calls" 'AT+ZNLOCKBAND')" 0 "band commands on lock timeout"
release_bands
flock -n "$LW_BANDS_LOCK" true || lw_fail "bands lock held during retry pause"
touch "$T/retry-release"
wait_log "modem OK:.*(attempt 2)" 12
lw_expect_eq "$(cat "$T/modem/bands")" 88080085 "mask after retry"
wait_gone 'lw-modem-mode' 5
[ ! -e "$T/bad-lock-order" ] || lw_fail "band command took the AT lock first"
echo ok
