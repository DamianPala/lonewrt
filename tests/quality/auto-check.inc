# R95a: late clean slots, alternating cells, silent slots and a changed session.
. /fw/tests/quality/auto.inc
case $1 in
    late | last)
        cat >>"$T/at-hook" <<'HOOK'
if [ "$command" = 'AT+ZNLOCKBAND=1,0,80000,0' ]; then
    for offset in 15 25 35 45 55; do
        [ "$offset" != 55 ] || [ "$LW_CHECK_CASE" != late ] || continue
        printf '%s * 130 3\n' "$((now + offset))"
    done >"$LW_TEST/pings"
fi
HOOK
        ;;
    alternating)
        cat >>"$T/at-hook" <<'HOOK'
if [ "$command" = 'AT+ZNLOCKBAND=1,0,80000,0' ]; then
    for offset in 27 47 67; do echo '43 62001 20' >"$LW_TEST/cell.$((now + offset))"; done
fi
HOOK
        ;;
    silent)
        cat >>"$T/at-hook" <<'HOOK'
[ "$command" != 'AT+ZNLOCKBAND=1,0,80000,0' ] || echo '* * 0 0' >"$LW_TEST/pings"
HOOK
        ;;
    session)
        echo 'if [ "$now" -ge 1110 ]; then echo 400 >"$LW_TEST/birth"; fi' >"$T/tick-hook"
        ;;
esac
export LW_CHECK_CASE=$1
auto_run 1195
case $1 in
    late) check_log 'check passed'; has_record; mask_is 80000 ;;
    last | alternating) check_log 'check failed'; lw_expect_eq "$(baseline)" 1180 'deadline' ;;
    silent | session)
        check_log 'check failed'
        [ "$(baseline)" -lt 1150 ]
        ;;
esac
echo ok
