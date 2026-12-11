# R148d, R137, R46c: a reply of `data off` or `data on` that the network refuses (the modem's code 500, as with no
# credit left) is one send and one counted SMS, and is not tried again: no pass after it sends it a second time,
# and the daily count grows by one for each reply. All numbers and messages are fake.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
export LW_SMSCTL_MAX=1000
notify_setup 7.50
admins_set +48000000001
remote_on
lw_net up down
passes 3
RS=/etc/lw-notify/sms-remote
sends() { grep -c ' send ' "$T/at-calls" || :; }
used() { if [ -f "$RS" ]; then wc -l <"$RS" | tr -d ' '; else echo 0; fi; }

# a send that fails with code 500 for as long as the file stays
echo 'FAIL' >"$T/at/SEND"
s0=$(sends)
u0=$(used)
sms_cmd +48000000001 'data off' "$(smsc_ts -5)"
passes 20
lw_expect_eq "$(($(sends) - s0))" 1 "data off: one send attempt, no retry"
lw_expect_eq "$(($(used) - u0))" 1 "data off: one counted SMS"
[ -f /etc/lw-data/off ] || lw_fail "data off did not run"
lw_expect_eq "$(grep -c 'remote: SMS not sent' "$T/syslog")" 1 "data off: one failure entry"
s1=$(sends)
u1=$(used)
sms_cmd +48000000001 'data on' "$(smsc_ts -5)"
passes 20
lw_expect_eq "$(($(sends) - s1))" 1 "data on: one send attempt, no retry"
lw_expect_eq "$(($(used) - u1))" 1 "data on: one counted SMS"
[ ! -e /etc/lw-data/off ] || lw_fail "data on did not run"
lw_expect_eq "$(grep -c 'remote: SMS not sent' "$T/syslog")" 2 "data on: one failure entry"
lw_expect_eq "$(grep -c '^ifup wwan$' "$T/events")" 1 "data on: one ifup"
echo ok
