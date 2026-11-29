# R95a: the slots stay on the send clock after a late OK.
. /fw/tests/quality/auto.inc
echo late >"$T/candidate-answer"
echo 23 >"$T/reply-after"
auto_run 1160
lw_expect_eq "$(candidate)" 1100 'actual send'
lw_expect_eq "$(awk '$1>=1100 {print $1; exit}' "$T/ping-calls")" 1125 'next full slot'
check_log 'check passed with planned end 3837'
has_record
echo ok
