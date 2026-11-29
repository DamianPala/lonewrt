# R95c/R95d: the planned way back is still checked while a write is blocked.
. /fw/tests/quality/auto.inc
cat >"$T/tick-hook" <<'HOOK'
if [ "$now" -ge 3820 ] && [ "$now" -lt 3880 ]; then
    mkdir -p /var/run/lw-family
    echo 3880 >/var/run/lw-family/negotiating
fi
if [ "$now" -ge 3840 ]; then
    echo 400 >"$LW_TEST/birth"
fi
HOOK
auto_run 3900
no_record
lw_expect_eq "$(baseline)" 3887 'first suitable retry after the mark'
wait_state 0 25440
check_log 'session lost'
echo ok
