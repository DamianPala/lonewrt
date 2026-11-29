. /fw/tests/quality/auto.inc
export LW_PLANNED=$1
cat >"$T/tick-hook" <<'HOOK'
[ "$now" -ge 3800 ] || return 0
if [ "$LW_PLANNED" = cap ] || [ "$now" -le 4060 ]; then
    echo "$((now * 625000))" >"$LW_QUALITY_STATS/wwan0/statistics/rx_bytes"
fi
HOOK
auto_run 4770
no_record
mask_is 80004
check_log 'check passed with planned end 3827'
case $1 in
    cap) lw_expect_eq "$(baseline)" 4727 '15-minute cap'; wait_state 0 5027 ;;
    quiet) [ "$(baseline)" -ge 4087 ] && [ "$(baseline)" -le 4100 ];;
esac
check_log ', planned end'
echo ok
