# R97/D354: the baseline at 20 s cannot clear an unanswered candidate set.
. /fw/tests/quality/auto.inc
echo lost >"$T/candidate-answer"
echo 1140 >"$T/apply-at"
auto_run 1130
has_record
mask_is 80004
lw_expect_eq "$(baseline)" '' 'no baseline write before the late mask'
auto_run 1170
no_record
mask_is 80004
lw_expect_eq "$(baseline)" 1140 'restore as soon as the late candidate appears'
wait_state 1 11940
check_log 'late candidate'
echo ok
