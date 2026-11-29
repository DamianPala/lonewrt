. /fw/tests/quality/auto.inc
case $1 in
    baseline-sent | before-outcome | after-outcome) touch "$T/keep-cell" ;;
esac
auto_run 1230 0 "$1"
has_record
case $1 in
    recorded) lw_expect_eq "$(candidate)" '' 'journal exists before any send' ;;
    *) lw_expect_eq "$(candidate)" 1100 'candidate sent before kill' ;;
esac
uci set lonewrt.modem.quality=off
auto_run 1310
no_record
mask_is 80004
grep -qx 'respawn 3600 5 0' "$T/procd"
grep -qx 'service delete lw-quality worker' "$T/procd-delete"
case $1 in
    recorded) lw_expect_eq "$(baseline)" '' 'no baseline write' ;;
    *) lw_expect_eq "$(baseline | wc -l)" 1 'baseline written exactly once' ;;
esac
case $1 in held) wait_state 0 11900 ;; *) wait_state 1 11900 ;; esac
auto_run 1320
[ ! -s "$T/procd" ]
echo ok
