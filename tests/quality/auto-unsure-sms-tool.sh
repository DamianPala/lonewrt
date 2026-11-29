# R97/D354: sms_tool's own alarm can fire before the modem applies the set.
. /fw/tests/quality/auto.inc
echo lost-2 >"$T/candidate-answer"
echo 1130 >"$T/apply-at"
auto_run 1120
lw_expect_eq "$(candidate)" 1100 'candidate sent once'
has_record
grep -q ' unsure ' "$Q/record" || lw_fail 'status 2 did not leave an unsure record'
mask_is 80004
lw_expect_eq "$(baseline)" '' 'no restore before the candidate takes effect'

auto_run 1170
no_record
mask_is 80004
lw_expect_eq "$(baseline)" 1130 'exactly one restore after the 30 s delay'
wait_state 1 11930
check_log 'late candidate'
check_log 'candidate refused' 0
echo ok
