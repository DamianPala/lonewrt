. /fw/tests/quality/auto.inc
case $1 in
    check) stop=1110 ;;
    held | hang) stop=1140 ;;
esac
if [ "$1" = hang ]; then
    echo 'if [ "$now" -ge 1140 ]; then touch "$LW_TEST/hang"; fi' >"$T/tick-hook"
fi
started=$(date +%s)
auto_run "$stop" 1
[ "$(($(date +%s) - started))" -lt 30 ] || lw_fail 'stop exceeded 30 s'
case $1 in
    check) no_record; mask_is 80004; wait_state 1 11910 ;;
    held) no_record; mask_is 80004; wait_state 0 11940 ;;
    hang) has_record; mask_is 80000; wait_state 0 11940 ;;
esac
if [ "$1" != hang ]; then check_log 'service stopped'; fi
echo ok
