# R95h: two actual check failures in a row impose the full 24-hour wait.
. /fw/tests/quality/auto.inc
touch "$T/keep-cell"
auto_run 1195
wait_state 1 11980
lw_uptime_set 11980
auto_run 12180
lw_expect_eq "$(baseline | tail -n 1)" 12160 'second check failed'
wait_state 2 98560
lw_uptime_set 26560
auto_run 26700
lw_expect_eq "$(candidate | wc -l)" 2 'no third candidate four hours later'
check_log 'check failed' 2
echo ok
