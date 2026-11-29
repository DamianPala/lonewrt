. /fw/tests/quality/auto.inc
export LW_RESTORE_CASE=$1
case $1 in
    error) echo error >"$T/baseline-answer" ;;
    unknown) echo lost >"$T/baseline-answer"; echo junk >"$T/mask-after-baseline" ;;
esac
cat >"$T/tick-hook" <<'HOOK'
[ "$now" -ge 1140 ] || return 0
uci -q set network.wwan.modes=all
case $LW_RESTORE_CASE in
    marks)
        mkdir -p /var/run/lw-family /var/run/lw-linkwatch
        if [ "$now" -lt 1200 ]; then
            echo 1200 >/var/run/lw-family/negotiating
        elif [ "$now" -lt 1260 ]; then
            echo 1260 >/var/run/lw-linkwatch/v4reserve
        fi
        ;;
    foreign) [ "$now" -lt 1150 ] || echo C0 >"$LW_TEST/mask" ;;
esac
HOOK
if [ "$1" = foreign ]; then echo error >"$T/baseline-answer"; fi
auto_run 1740
case $1 in
    marks) no_record; lw_expect_eq "$(baseline)" 1260 'both marks expired'; mask_is 80004 ;;
    error)
        has_record
        lw_expect_eq "$(baseline | wc -l)" 10 'one baseline write per minute'
        [ "$(baseline | head -1)" = 1140 ]
        ;;
    unknown) has_record; check_log 'baseline write result unknown';;
    foreign)
        no_record
        lw_expect_eq "$(baseline)" 1140 'stop writes after reading the foreign mask'
        mask_is C0
        check_log 'mask set elsewhere'
        ;;
esac
echo ok
