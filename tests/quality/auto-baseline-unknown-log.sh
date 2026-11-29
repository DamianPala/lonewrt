# R98: a lost set followed by a readable candidate is logged at most once an hour.
. /fw/tests/quality/auto.inc
echo lost-2 >"$T/baseline-answer"
cat >"$T/tick-hook" <<'HOOK'
if [ "$now" = 1140 ]; then uci set network.wwan.modes=all; fi
HOOK
auto_run 1270
has_record
mask_is 80000
lw_expect_eq "$(baseline | xargs)" '1140 1200 1260' 'three unsure writes in the first hour'
check_log 'baseline write result unknown'

lw_uptime_set 4740
auto_run 4750
has_record
check_log 'baseline write result unknown' 2
lw_expect_eq "$(awk '/baseline write result unknown/ {print $1}' "$T/syslog" | xargs)" \
    '1140 4740' 'unknown results logged an hour apart'
echo ok
