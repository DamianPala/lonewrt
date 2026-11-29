# R96a/R95h/R97g: ERROR and OK with the old mask are refused and both count.
. /fw/tests/quality/auto.inc
touch "$T/keep-cell"
echo error >"$T/candidate-answer"
auto_run 1130
lw_expect_eq "$(candidate)" 1100 'ERROR candidate'
no_record
wait_state 1 11900
echo old-ok >"$T/candidate-answer"
lw_uptime_set 11900
auto_run 12020
lw_expect_eq "$(candidate | wc -l)" 2 'OK candidate with no change'
lw_expect_eq "$(baseline)" '' 'no baseline write after refusal'
no_record
wait_state 2 98400
lw_uptime_set 26400
auto_run 26560
lw_expect_eq "$(candidate | wc -l)" 2 'second refusal holds for 24 h'
check_log 'candidate refused' 2
echo ok
