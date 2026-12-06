# R35-37 and R113c-d: the page and Telegram use one pending query and one reading.
. /fw/tests/lib.sh
. /fw/tests/notify/helpers.inc
notify_setup 7.50
action=/usr/libexec/lw-balance-action

"$action" query >/dev/null
sms_in 1 1466 '11/07/26 10:00:00' 'Imate: 12.38 do 05.01.;'
"$action" poll >/dev/null
passes 2
expect_sent 0
tg_push "$TG_CHAT" /status
pass
expect_last 'Balance: 12.38 EUR'
tg_push "$TG_CHAT" /balance
pass
expect_last '<b>Balance: 12.38 EUR</b>'
lw_expect_eq "$(sms_out)" 1 "chat got the cached answer"
lw_uptime_add 120
"$action" query >/dev/null

lw_uptime_add 60
lw-notify balance
lw_expect_eq "$(sms_out)" 2 "weekly collision did not send"
tg_push "$TG_CHAT" /balance
( flock -n 8; pass ) 8>/tmp/lw-balance.lock
expect_last 'asked 61 s ago'
lw_expect_eq "$(sms_out)" 2 "chat joined the LuCI query"
n=$(sent)
lw_uptime_add 120
pass
expect_last 'No answer from Telekom yet'

sms_in 2 1466 '11/07/26 10:01:00' 'Imate: 0.31 do 05.01.;'
"$action" poll >/dev/null
passes 2
expect_sent $((n + 2))
expect_last 'Balance: 0.31 EUR'
expect_last 'Top up at least 7.50 EUR'
sms_in 3 1466 '11/07/26 10:02:00' 'Imate: 0.32 do 05.01.;'
passes 2
expect_sent $((n + 2))

lw-notify balance
lw_expect_eq "$(sms_out)" 3 "weekly query after the lock expired"
lw_uptime_add 120
"$action" query >/dev/null
sms_in 4 1466 '11/07/26 10:03:00' 'Imate: 99.00 do 05.01.;'
sms_in 5 1466 '11/07/26 10:04:00' 'Imate: 0.29 do 05.01.;'
passes 2
expect_sent $((n + 3))
expect_last 'Top up at least 7.50 EUR'
lw_expect_eq "$("$action" state | jsonfilter -e '@.amount')" 0.29 "real reply after forged reply"

# The bot keeps forwarding ordinary SMS even when the helper already read the store.
sms_in 6 +38200000111 '11/07/26 10:05:00' 'ordinary SMS'
"$action" poll >/dev/null
passes 2
expect_last 'ordinary SMS'
echo ok
