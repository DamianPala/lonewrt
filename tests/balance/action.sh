# R109c, R109d, R113a-c: the action works on an image without the notification service.
. /fw/tests/lib.sh
. /fw/tests/notify/helpers.inc
notify_setup 7.50
uci -q delete lonewrt.notify.token
uci -q delete lonewrt.notify.chat
uci -q commit lonewrt

action() {
    reply=$(/usr/libexec/lw-balance-action "$1")
    lw_expect_eq "$(printf '%s\n' "$reply" | wc -l)" 1 "one JSON line for $1"
    lw_expect_eq "$(field code)" "$2" "$1 response code"
    case $2 in ok) expected=true ;; *) expected=false ;; esac
    lw_expect_eq "$(field ok)" "$expected" "$1 response flag"
}
field() { printf '%s\n' "$reply" | jsonfilter -e "@.$1"; }
readings() { grep -c ' -s ME -j recv$' "$T/at-calls" || :; }

action state ok
lw_expect_eq "$(cat "$T/at-calls")" "" "state does not use the modem"
action poll no_window
lw_expect_eq "$(cat "$T/at-calls")" "" "poll without a window does not use the modem"
action bogus invalid_action

( flock -n 9; : >"$T/locked"; sleep 3 ) 9>/tmp/lw-at.lock &
holder=$!
while [ ! -e "$T/locked" ]; do sleep 1; done
action query modem_busy
wait "$holder"

echo 999990000000123 >"$T/modem/imsi"
action query no_preset
lw_expect_eq "$(field mccmnc)" 99999 "unsupported MCC-MNC"
: >"$T/at-calls"
action query no_preset
lw_expect_eq "$(cat "$T/at-calls")" "" "known unsupported SIM causes no modem access"
lw_reboot_sim
echo 297020000000123 >"$T/modem/imsi"
echo NOTSENT >"$T/at/SEND"
action query send_failed
action poll no_window
[ ! -e /etc/lw-balance/lastbal ] || lw_fail "failed send wrote a balance"
rm -f "$T/at/SEND"

# This SMS is already in ME, even though its SMSC time is ahead of the clock.
sms_in 1 1466 '11/09/26 11:20:00' 'Imate: 99.99 do 05.01.;'
action query ok
lw_expect_eq "$(field channel)" luci "query channel"
action poll ok
lw_expect_eq "$(field amount)" "" "snapshot message was excluded"
reads=$(readings)
action poll poll_interval
lw_expect_eq "$(field retry_after)" 15 "time until next poll"
lw_expect_eq "$(readings)" "$reads" "no second store read"

lw_uptime_add 60
(
    flock -n 8
    action query rate_limited
    lw_expect_eq "$(field retry_after)" 60 "cooldown is reported while the reader holds the lock"
) 8>/tmp/lw-balance.lock
lw_expect_eq "$(sms_out)" 1 "one send"
lw_uptime_add 539
sms_in 2 1466 '11/07/26 10:00:00' 'Imate: 12.38 do 05.01.;'
action poll ok
lw_expect_eq "$(field amount)" 12.38 "read at 9:59 counted despite SMSC clock"
lw_expect_eq "$(field currency)" EUR "currency is stored"

lw_uptime_add 2
action poll poll_interval
lw_uptime_add 13
sms_in 3 1466 '11/07/26 10:01:00' 'Imate: 12.39 do 05.01.;'
action poll ok
lw_expect_eq "$(field amount)" 12.39 "final read counted"
reads=$(readings)
sms_in 4 1466 '11/07/26 10:02:00' 'Imate: 12.40 do 05.01.;'
lw_uptime_add 15
action poll no_window
lw_expect_eq "$(readings)" "$reads" "final read happens once"
action state ok
lw_expect_eq "$(field amount)" 12.39 "final reading persisted"
lw_expect_eq "$(sent)" 0 "no Telegram delivery"
lw_expect_eq "$(ls "$T/modem/sms" | wc -l)" 4 "poll leaves the modem store alone"

action query ok
sms_in 5 1466 '11/07/26 10:01:00' 'Imate: 12.39 do 05.01.;'
mv_fail /etc/lw-balance/lastbal
action poll ok
lw_expect_eq "$(field amount)" 12.39 "identical reading did not need a flash write"
mv_ok
echo ok
