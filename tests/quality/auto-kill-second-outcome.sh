# R97g: a kill immediately after journalling the second failure cannot reapply it.
. /fw/tests/quality/auto.inc
touch "$T/keep-cell"
echo error >"$T/candidate-answer"
auto_run 1120
wait_state 1 11900
lw_uptime_set 11900
auto_run 12030 0 after-outcome
has_record
wait_state 2 98400
before=$(cat "$Q/outcomes")
auto_run 12100
no_record
lw_expect_eq "$(cat "$Q/outcomes")" "$before" 'replayed outcome'
lw_uptime_set 26700
auto_run 26820
lw_expect_eq "$(candidate | wc -l)" 2 '24 h wait still holds'
echo ok
