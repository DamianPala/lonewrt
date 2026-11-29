# R96: a descendant of an AT call must never keep the bands lock alive.
. /fw/tests/lib.sh
. /fw/tests/modem/helpers.inc
modem_setup 1,3,8,20,28,32
. /usr/lib/lw/common.sh
. /usr/lib/lw/bands.sh

# R96: isolate the bands descriptor by keeping the AT lock in the flock process.
LW_TEST_FLOCK=$(command -v flock)
export LW_TEST_FLOCK LW_AT_LOCK
mkdir "$T/bin"
cat >"$T/bin/flock" <<'FLOCK'
#!/bin/sh
if [ "$1" != "$LW_AT_LOCK" ]; then
    exec "$LW_TEST_FLOCK" "$@"
fi
exec 6>"$1"
"$LW_TEST_FLOCK" -x 6 || exit 1
shift
"$@" 6>&-
FLOCK
chmod +x "$T/bin/flock"
export PATH="$T/bin:$PATH"

check_child() {
    pid=$(cat "$T/at/child-$1")
    kill -0 "$pid" || lw_fail "AT descendant died before the lock probe"
    flock -n "$LW_BANDS_LOCK" true || lw_fail "AT descendant kept the bands lock ($1)"
    kill "$pid"
}

if [ "${1:-}" != boot ]; then
    for cmd in AT_ZNLOCKBAND_ AT_ZNLOCKBAND_1_0_88080085_0; do
        touch "$T/at/child-$cmd"
        echo 880800C5 >"$T/modem/bands"
        lw_bands_lock 1 || lw_fail "could not take the bands lock"
        lw_bands_set 88080085 2 || lw_fail "could not set bands"
        lw_bands_unlock
        check_child "$cmd"
        rm "$T/at/child-$cmd"
    done
fi

echo 0,0,0 >"$T/modem/zsnt"
touch "$T/at/child-AT_ZSNT_6_0_0" "$T/at/child-AT_CPMS_"
sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_log 'modem OK' 15
wait_gone 'lw-modem-mode' 5
check_child AT_ZSNT_6_0_0
check_child AT_CPMS_
echo ok
