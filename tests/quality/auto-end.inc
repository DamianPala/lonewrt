. /fw/tests/quality/auto.inc
trigger=1110
case $1 in *-held | session | silent | slow) trigger=1140 ;; esac
action=${1%-check}
action=${action%-held}
export LW_END_TRIGGER=$trigger LW_END_ACTION=$action
cat >"$T/tick-hook" <<'HOOK'
[ "$now" -ge "$LW_END_TRIGGER" ] && [ ! -e "$LW_TEST/triggered" ] || return 0
: >"$LW_TEST/triggered"
case $LW_END_ACTION in
    edge) uci set network.wwan.modes=all ;;
    foreign) echo C0 >"$LW_TEST/mask" ;;
    manual) echo 80004 >"$LW_TEST/mask" ;;
    session) echo 400 >"$LW_TEST/birth" ;;
    silent) echo '* * 0 0' >"$LW_TEST/pings" ;;
    slow) echo '* * 220 3' >"$LW_TEST/pings" ;;
esac
HOOK
auto_run 1310
no_record
case $action in
    foreign) mask_is C0; check_log 'mask set elsewhere'; [ -z "$(baseline)" ] ;;
    manual) mask_is 80004; [ -z "$(baseline)" ]; check_log 'baseline put back elsewhere' ;;
    *) mask_is 80004; [ "$(baseline | wc -l)" = 1 ] ;;
esac
case $1 in
    edge-check | manual-check | foreign-check) wait_state 1 11900 ;;
    edge-held | session | silent) wait_state 0 22740 ;;
    manual-held | foreign-held | slow) wait_state 0 11940 ;;
esac
echo ok
