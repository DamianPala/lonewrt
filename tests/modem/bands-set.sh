# R11a, R96a: the read-back decides whether a band write took effect.
. /fw/tests/lib.sh
. /fw/tests/modem/helpers.inc
modem_setup
. /usr/lib/lw/common.sh
. /usr/lib/lw/bands.sh

check_set() {
    : >"$T/at-calls"
    rc=0
    lw_bands_set 88080085 2 || rc=$?
    lw_expect_eq "$rc" "$1" "$4 status"
    lw_expect_eq "$LW_BANDS_NOW" "$2" "$4 read-back"
    lw_expect_eq "$(count "$T/at-calls" 'AT+ZNLOCKBAND=')" "$3" "$4 write count"
}

lw_bands_lock 1 || lw_fail "could not take the bands lock"
echo 00088080085 >"$T/modem/bands"
check_set 0 88080085 0 "already matched"
echo 880800C5 >"$T/modem/bands"
check_set 0 88080085 1 "accepted write"
lw_expect_eq "$(cat "$T/modem/bands")" 88080085 "stored mask"
echo 880800C5 >"$T/modem/bands"
lw_at_override 'AT+ZNLOCKBAND=1,0,88080085,0' ERROR
check_set 1 880800C5 1 "refused write"
lw_expect_eq "$(cat "$T/modem/bands")" 880800C5 "stored mask after refusal"
rm "$T/at/AT_ZNLOCKBAND_1_0_88080085_0"
touch "$T/modem/drop-band-readback"
check_set 2 '' 1 "unknown read-back"
lw_expect_eq "$(cat "$T/modem/bands")" 88080085 "stored mask without read-back"
lw_at_override 'AT+ZNLOCKBAND?' SILENT
check_set 2 '' 0 "unknown first read"
lw_at_override 'AT+ZNLOCKBAND?' HANG
check_set 124 '' 0 "first read timeout"
rm "$T/at/AT_ZNLOCKBAND_"
echo 880800C5 >"$T/modem/bands"
lw_at_override 'AT+ZNLOCKBAND=1,0,88080085,0' OK
check_set 1 880800C5 1 "OK with old mask"
rm "$T/at/AT_ZNLOCKBAND_1_0_88080085_0"
echo ERROR >"$T/modem/band-set-reply"
check_set 0 88080085 1 "ERROR with wanted mask"

for invalid in junk 10000000000000000; do
    LW_BANDS_NOW=88080085
    : >"$T/at-calls"
    rc=0
    lw_bands_set "$invalid" 2 || rc=$?
    lw_expect_eq "$rc" 2 "invalid wanted mask status"
    lw_expect_eq "$LW_BANDS_NOW" '' "invalid wanted mask result"
    lw_expect_eq "$(count "$T/at-calls" AT+)" 0 "AT commands for invalid wanted mask"
done
lw_bands_unlock
echo ok
