# R96, R96a: a timeout can occur after the modem has already stored the mask.
. /fw/tests/lib.sh
. /fw/tests/modem/helpers.inc
modem_setup 1,3,8,20,28,32
. /usr/lib/lw/common.sh
. /usr/lib/lw/bands.sh
echo HANG >"$T/modem/band-set-reply"

if [ "${1:-}" != boot ]; then
    lw_bands_lock 1 || lw_fail "could not take the bands lock"
    for expected in 88080085 ''; do
        : >"$T/at-calls"
        echo 880800C5 >"$T/modem/bands"
        [ -n "$expected" ] || touch "$T/modem/drop-band-readback"
        rc=0
        lw_bands_set 88080085 1 || rc=$?
        lw_expect_eq "$rc" 124 "band write timeout status"
        lw_expect_eq "$(count "$T/at-calls" 'AT+ZNLOCKBAND?')" 2 "reads across write timeout"
        lw_expect_eq "$LW_BANDS_NOW" "$expected" "read-back after write timeout"
    done
    lw_bands_unlock
fi

echo 880800C5 >"$T/modem/bands"
: >"$T/at-calls"
export LW_MODEM_AT_LIMIT=1
sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_log 'modem OK:.*(attempt 2)' 15
lw_expect_eq "$(count "$T/at-calls" 'AT+ZNLOCKBAND?')" 3 "boot reads across write timeout"
lw_expect_eq "$(count "$T/at-calls" 'AT+ZNLOCKBAND=')" 1 "boot writes across write timeout"
wait_gone 'lw-modem-mode' 5
no_orphans
echo ok
