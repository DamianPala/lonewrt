# R96a/R97: the set took effect although the command never answered.
. /fw/tests/quality/auto.inc
echo lost >"$T/candidate-answer"
echo 1100 >"$T/apply-at"
auto_run 1150
lw_expect_eq "$(baseline | wc -l)" 1 'one restore after the lost answer'
mask_is 80004
no_record
check_log 'late candidate'
check_log 'check passed' 0
echo ok
