# R97g: the stop starts a fresh three-hour wait for an uncommitted planned return.
. /fw/tests/quality/auto.inc
cat >"$T/tick-hook" <<'HOOK'
[ "$now" -lt 3820 ] || {
    mkdir -p /var/run/lw-family
    echo "$((now + 60))" >/var/run/lw-family/negotiating
}
HOOK
auto_run 3927 1
has_record
lw_expect_eq "$(baseline)" '' 'restore blocked during stop'
wait_state 0 14727
lw_expect_eq "$(awk 'NR==1 {print $2}' "$Q/outcomes")" 14727 'wait from stop'
saved=$(cat "$Q/outcomes")
rm /var/run/lw-family/negotiating "$T/tick-hook"
auto_run 4010
no_record
lw_expect_eq "$(cat "$Q/outcomes")" "$saved" 'restart preserved the committed wait'
echo ok
