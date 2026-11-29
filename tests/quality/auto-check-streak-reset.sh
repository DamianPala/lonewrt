# R95h: a passed check breaks two otherwise consecutive failures.
. /fw/tests/quality/auto.inc
touch "$T/keep-cell"
auto_run 1195
wait_state 1 11980

rm "$T/keep-cell"
lw_uptime_set 11980
cat >"$T/tick-hook" <<'HOOK'
if [ "$now" = 12110 ]; then
    {
        awk '{print $6}' /var/run/lw-quality/record
        awk 'NR==1 {print $3}' /var/run/lw-quality/outcomes
    } >"$LW_TEST/held-streak"
fi
HOOK
auto_run 12120 1
lw_expect_eq "$(xargs <"$T/held-streak")" 'held 0' 'streak immediately after the passed check'
no_record
check_log 'check passed'
wait_state 0 22900

echo '41 60001 3' >"$T/cell"
touch "$T/keep-cell"
slow
lw_uptime_set 23000
auto_run 23200
no_record
lw_expect_eq "$(baseline | tail -n 1)" 23180 'third check failed'
wait_state 1 33980
lw_expect_eq "$(awk 'NR==1 {print $2}' "$Q/outcomes")" 33980 'three-hour wait'
check_log 'check failed' 2
echo ok
