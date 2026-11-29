# R96b/R97e: a canonical zero foreign mask must survive outcome replay.
. /fw/tests/quality/auto.inc
echo 'if [ "$now" -ge 1140 ]; then echo 0000 >"$LW_TEST/mask"; fi' >"$T/tick-hook"
auto_run 1200 0 before-outcome
has_record
[ ! -e "$Q/outcomes" ] || lw_fail 'outcome committed before the kill'
uci set lonewrt.modem.quality=off
auto_run 1250
no_record
wait_state 0 11940
check_log 'mask set elsewhere'
lw_expect_eq "$(baseline)" '' 'foreign zero is left in place'
grep -qx 'service delete lw-quality worker' "$T/procd-delete"
echo ok
