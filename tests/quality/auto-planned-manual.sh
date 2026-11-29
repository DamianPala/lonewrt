# R96b: read-back of the candidate proves the attempted restore was refused.
. /fw/tests/quality/auto.inc
echo error >"$T/baseline-answer"
cat >"$T/tick-hook" <<'HOOK'
if [ "$now" -ge 3837 ]; then echo 80004 >"$LW_TEST/mask"; fi
HOOK
auto_run 3850
no_record
check_log 'baseline put back elsewhere'
check_log ', planned end' 0
lw_expect_eq "$(baseline)" 3827 'one refused restore'
wait_state 0 14637
if grep -q '^cell ' "$Q/outcomes"; then lw_fail 'manual return escalated the length'; fi
echo ok
