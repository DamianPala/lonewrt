# R95/R95a/R97: real write, original cell rejected, logs and read-back.
. /fw/tests/quality/auto.inc
touch "$T/keep-cell"
auto_run 1195
lw_expect_eq "$(candidate)" 1100 'candidate sent once'
lw_expect_eq "$(baseline)" 1180 'baseline sent at the check deadline'
mask_is 80004
no_record
wait_state 1 11980
grep -qE 'exclusion started.*41/60001 B3 family=4.*minute\[.*slot10\[.*slot20\[.*slot30\[.*length=2700' "$T/syslog"
check_log 'check failed'
check_log 'exclusion ended'
echo ok
