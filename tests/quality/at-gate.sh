. /fw/tests/quality/helpers.inc
marker=/var/run/lw-modem-mode.done
rm -f "$marker"
lw_uptime_set 300
run 3
count_pings 0
[ ! -s "$T/at-calls" ] || lw_fail "AT before startup completed"
: >"$marker"
lw_uptime_set 299
run 1
count_pings 0
[ ! -s "$T/at-calls" ] || lw_fail "AT before 300 s"
lw_uptime_set 300
run 1
count_pings 6
[ -s "$T/at-calls" ] || lw_fail "completion did not release the gate"
[ ! -e /tmp/lw-modem-mode.lock ] || lw_fail "worker touched the startup lock"
echo ok
