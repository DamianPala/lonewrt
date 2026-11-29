# R96a, R12b: only a usable modem reply yields a mask, and a timeout stays distinct.
. /fw/tests/lib.sh
. /fw/tests/modem/helpers.inc
modem_setup
. /usr/lib/lw/common.sh
. /usr/lib/lw/bands.sh

check_read() {
    rc=0
    lw_bands_read 1 || rc=$?
    lw_expect_eq "$rc" "$1" "band read status"
    lw_expect_eq "$LW_BANDS_NOW" "$2" "band read result"
}

check_read 0 880800C5
for raw in 880800c5 000880800C5; do
    printf '%s\n' "$raw" >"$T/modem/bands"
    check_read 0 880800C5
done
for reply in SILENT '+ZNLOCKBAND:' '+ZNLOCKBAND: 88080085,' '+ZNLOCKBAND: zz,0' \
        '+ZNLOCKBAND: 88080085,x'; do
    lw_at_override 'AT+ZNLOCKBAND?' "$reply"
    check_read 1 ''
done
for reply in '+ZNLOCKBAND: 80000000000000000,0' "$(printf '%s\n' \
        '+ZNLOCKBAND: 88080085,0' '+ZNLOCKBAND:')"; do
    lw_at_override 'AT+ZNLOCKBAND?' "$reply"
    check_read 1 ''
done
lw_at_override 'AT+ZNLOCKBAND?' '+ZNLOCKBAND: 0008000000000000000,0'
check_read 0 8000000000000000
lw_at_override 'AT+ZNLOCKBAND?' HANG
check_read 124 ''
no_orphans
echo ok
