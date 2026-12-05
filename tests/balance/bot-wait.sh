# R35, R113a, R113c: the bot's queries wait a bounded time for the locks, a LuCI click does not.
. /fw/tests/lib.sh
. /fw/tests/notify/helpers.inc
notify_setup 7.50
passes 2
helper=/usr/libexec/lw-balance-action

# a briefly busy modem (the bot's own counter read, a page's poll) does not drop the weekly query
( flock 9; sleep 2 ) 9>/tmp/lw-at.lock &
holder=$!
sleep 1
lw-notify balance
wait "$holder"
lw_expect_eq "$(sms_out)" 1 "weekly query waited for the AT lock"

# the click never waits (R113a)
lw_uptime_add 120
( flock 9; sleep 2 ) 9>/tmp/lw-at.lock &
holder=$!
sleep 1
lw_expect_eq "$("$helper" query | jsonfilter -e '@.code')" modem_busy "click on a busy modem"
wait "$holder"
lw_expect_eq "$(sms_out)" 1 "refused click sent nothing"

# a weekly query during a click whose send fails sends itself
lw_uptime_add 120
echo SLOWFAIL >"$T/at/SEND"
"$helper" query >"$T/click" &
click=$!
sleep 1
lw-notify balance
wait "$click"
lw_expect_eq "$(jsonfilter -i "$T/click" -e '@.code')" send_failed "the click's send failed"
lw_expect_eq "$(sms_out)" 2 "weekly query sent after the failed click"

# a weekly query during a click whose send succeeds joins it: no second SMS
lw_uptime_add 120
echo SLOW >"$T/at/SEND"
"$helper" query >"$T/click" &
click=$!
sleep 1
lw-notify balance
wait "$click"
lw_expect_eq "$(jsonfilter -i "$T/click" -e '@.code')" ok "the click's send went out"
lw_expect_eq "$(sms_out)" 3 "weekly query joined the click"
echo ok
