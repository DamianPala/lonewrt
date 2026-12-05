# R12a/R113b-c: competing sends and reads serialize on the same router state.
. /fw/tests/lib.sh
. /fw/tests/notify/helpers.inc
notify_setup 7.50
passes 2

helper=/usr/libexec/lw-balance-action
"$helper" query >"$T/query1" &
one=$!
lw-notify balance &
weekly=$!
"$helper" query >"$T/query2" &
two=$!
wait "$one"
wait "$weekly"
wait "$two"
lw_expect_eq "$(sms_out)" 1 "one SMS from three concurrent callers"

sms_in 1 1466 '11/07/26 10:00:00' 'Imate: 12.00 do 05.01.;'
lw_uptime_add 601
: >"$T/at-calls"
"$helper" poll >"$T/poll1" &
one=$!
"$helper" poll >"$T/poll2" &
two=$!
wait "$one"
wait "$two"
lw_expect_eq "$(grep -c ' -s ME -j recv$' "$T/at-calls")" 1 "one final modem read"
lw_expect_eq "$("$helper" state | jsonfilter -e '@.amount')" 12.00 "reply found at 10:01 counts"

# The final read can wait through several busy passes, without reopening a page left idle.
lw_uptime_add 120
"$helper" query >/dev/null
sms_in 2 1466 '11/07/26 10:01:00' 'Imate: 13.00 do 05.01.;'
lw_uptime_add 601
(
    flock -n 8
    for delay in 0 20 20; do
        lw_uptime_add "$delay"
        lw_expect_eq "$("$helper" poll | jsonfilter -e '@.code')" modem_busy "final read waits"
    done
) 8>/tmp/lw-at.lock
lw_uptime_add 9
lw_expect_eq "$("$helper" poll | jsonfilter -e '@.amount')" 13.00 "final read after busy modem"
lw_expect_eq "$("$helper" poll | jsonfilter -e '@.code')" no_window "final read is used"

# R113b: a modem busy for longer does not keep the window open; it ends 2 min after the 10 min.
lw_uptime_add 120
"$helper" query >/dev/null
lw_uptime_add 601
(
    flock -n 8
    for delay in 0 20 20 20 20 20; do
        lw_uptime_add "$delay"
        lw_expect_eq "$("$helper" poll | jsonfilter -e '@.code')" modem_busy "final read retries"
    done
    lw_uptime_add 20
    lw_expect_eq "$("$helper" poll | jsonfilter -e '@.code')" no_window "final read gives up"
) 8>/tmp/lw-at.lock

# R109c: cgi-io gets exact command lines, with both modem operations confined to write.
acl=/usr/share/rpcd/acl.d/lw-balance.json
acl_entry() {
    jsonfilter -i "$acl" -e "@['lw-balance'].$1.file['$helper $2'][0]"
}
lw_expect_eq "$(acl_entry read state)" exec "read-only action grant"
for action in query poll; do
    lw_expect_eq "$(acl_entry write "$action")" exec "write grant for $action"
    lw_expect_eq "$(acl_entry read "$action")" "" "no read grant for $action"
done
bare=$(jsonfilter -i "$acl" -e "@['lw-balance'].read.file['$helper'][0]" || :)
lw_expect_eq "$bare" "" "no bare binary grant"
echo ok
