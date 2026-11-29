# R97: with no known candidate, two baseline reads at least 60 s apart close it.
. /fw/tests/quality/auto.inc
echo lost >"$T/candidate-answer"
echo 99999 >"$T/apply-at"
auto_run 1150
has_record
auto_run 1190
no_record
lw_expect_eq "$(baseline)" '' 'the modem never applied the candidate'
wait_state 1 11960
echo ok
