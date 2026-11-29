# R96b/R97g: a late effect of our own restore completes the planned return.
. /fw/tests/quality/auto.inc
echo lost-2 >"$T/baseline-answer"
echo 3857 >"$T/apply-at"
auto_run 3870
lw_expect_eq "$(baseline)" 3827 'exactly one planned restore attempt'
no_record
mask_is 80004
check_log ', planned end'
check_log 'baseline put back elsewhere' 0
lw_expect_eq "$(awk 'NR==1 {print $2}' "$Q/outcomes")" 4157 'five minutes from late read-back'
grep -qx 'cell 1100 3827 41/60001 1' "$Q/outcomes" || lw_fail 'tier history was not kept'
echo ok
